import Foundation
import ShadowCore
import ShadowStore

public enum ModuleChangeError: ShadowError {
  case settingsAbsent
  case refused(ModuleSelectionError)
  case store(StoreError)
  case record(MemoirRecordError)
  case issue(CommandIssueError)
  case clock(CalendarError)

  public var code: String {
    switch self {
    case .settingsAbsent: "memoir_modules.settings_absent"
    case .refused(let refusal): refusal.code
    case .store(let error): error.code
    case .record(let error): error.code
    case .issue(let error): error.code
    case .clock(let error): error.code
    }
  }

  public var errorDescription: String? {
    switch self {
    case .settingsAbsent: "Modules are chosen once the home currency is set."
    case .refused(let refusal): refusal.errorDescription
    case .store(let error): error.errorDescription
    case .record(let error): error.errorDescription
    case .issue(let error): error.errorDescription
    case .clock(let error): error.errorDescription
    }
  }

  init(_ error: StoreError) {
    switch error {
    case .aborted(let inner as ModuleChangeError): self = inner
    case .aborted(let inner as ModuleSelectionError): self = .refused(inner)
    case .aborted(let inner as MemoirRecordError): self = .record(inner)
    case .aborted(let inner as CommandIssueError): self = .issue(inner)
    case .aborted(let inner as CommandRefusal): self = .issue(.refused(inner))
    case .aborted(let inner as CalendarError): self = .clock(inner)
    case .aborted(let inner as StoreError): self = .store(inner)
    default: self = .store(error)
    }
  }
}

/// What one module change does, or would do: the selection before and after, the quests it pauses, the day money starts to be scored from when this
/// change sets it, the pause it begins or ends when it turns Hero off or back on, the Health reader it clears and whether Activity leaves iCloud,
/// after which the app reroutes sync.
public struct ModuleChange: Sendable, Equatable {
  public let before: ModuleSelection
  public let after: ModuleSelection
  public let pausedQuests: [UUID]
  public let moneyScoredFrom: LocalDate?
  public let heroPause: HeroPauseChange?
  public let clearedReader: HealthReaderDesignation?
  public let activityLeavesICloud: Bool

  public var turnedOn: Set<MemoirModule> { after.modules.subtracting(before.modules) }
  public var turnedOff: Set<MemoirModule> { before.modules.subtracting(after.modules) }
}

/// The only writer of the settings record's module fields, in one main-store write. A change names only the modules the owner turned on or off and is
/// applied to the selection as the write reads it, so a change made meanwhile on another device to another module survives; besides those modules, only
/// the fields of a merge that read as a nearer valid selection are written, back to what it reads as.
///
/// While Quests is off every quest replay holds active is paused (`quest.update` with `active` false); turning Quests on reactivates nothing. While Body
/// is off the Health reader is cleared, whichever device holds it, and Activity stays off iCloud. `enforce` applies both to what arrived from a device
/// that had not yet seen the change. Turning Hero and Money on together for the first time sets `moneyScoredFrom` to the account's day, once, as
/// `startScoring` does for a vault that had both on before money was scored. Once money is scored, turning Hero off begins a `HeroPauseRecord` on the
/// account's day and turning it on ends the open ones there, so a period Hero was off for any part of is not judged (D2); `settlePauses` ends a pause
/// left open beside Hero on, as two devices' changes can merge, and `enforce` begins one when Hero is off with none open. Quests are those of the
/// projection as the last commit left it, so after a replay halt the quests of commands past it are not seen.
public struct ModuleChanges: Sendable {
  public let stores: MemoirStores
  public let issuer: CommandIssuerSource
  /// The trusted wall clock the issuer stamps with, for the account's day.
  public let now: @Sendable () -> Date

  public init(stores: MemoirStores, issuer: CommandIssuerSource, now: @escaping @Sendable () -> Date) {
    self.stores = stores
    self.issuer = issuer
    self.now = now
  }

  /// What `apply` would do as the vault now stands, writing nothing, so the owner can be asked before quests are paused.
  public func preview(_ module: MemoirModule, enabled: Bool) async throws(ModuleChangeError) -> ModuleChange {
    try await preview([module: enabled])
  }

  public func preview(_ changes: [MemoirModule: Bool]) async throws(ModuleChangeError) -> ModuleChange {
    let source = issuer
    let now = now
    return try await call { () async throws(StoreError) in
      try await stores.main.read { transaction in try Self.plan(.change(changes), in: transaction, issuer: source, now: now).change }
    }
  }

  @discardableResult
  public func apply(_ module: MemoirModule, enabled: Bool) async throws(ModuleChangeError) -> ModuleChange {
    try await apply([module: enabled])
  }

  /// Several modules at once, for a step no single module makes valid, such as turning Hero and Quests on beside Journal alone.
  @discardableResult
  public func apply(_ changes: [MemoirModule: Bool]) async throws(ModuleChangeError) -> ModuleChange {
    try await write(.change(changes))
  }

  /// Pauses the quests that are active while Quests is off and clears a Health reader or Activity on iCloud while Body is off; nil, writing nothing,
  /// when nothing needs it or the vault has no settings yet. While Hero is off with money scored and no pause is open (Hero was off when the vault
  /// reached this build, or went off on a build that writes no pause, or a merge or another device ended the pause), it begins one on the first day of
  /// the oldest ended period still to close, or on the account's day, so the months Hero was off for are not judged; that write alone returns nil.
  @discardableResult
  public func enforce() async throws(ModuleChangeError) -> ModuleChange? {
    let source = issuer
    let now = now
    let needed = try await call { () async throws(StoreError) in
      try await stores.main.read { transaction in try Self.plan(.enforce, in: transaction, issuer: source, now: now).needsWrite }
    }
    guard needed else { return nil }
    let change = try await write(.enforce)
    return change.pausedQuests.isEmpty && change.clearedReader == nil && !change.activityLeavesICloud ? nil : change
  }

  /// Sets `moneyScoredFrom` to the account's day while Hero and Money are both on and it is still unset, as on a vault from before money was scored, so
  /// no period that ended earlier is ever closed (D23); nil, writing nothing, otherwise. The closer calls it before it looks for periods to close.
  @discardableResult
  public func startScoring() async throws(ModuleChangeError) -> LocalDate? {
    let main = stores.main
    let source = issuer
    let now = now
    let needed = try await call { () async throws(StoreError) in
      try await main.read { transaction in try Self.scoringDay(in: transaction, issuer: source, now: now) != nil }
    }
    guard needed else { return nil }
    return try await call { () async throws(StoreError) in
      try await main.write { transaction -> LocalDate? in
        guard let day = try Self.scoringDay(in: ReadTransaction(database: transaction.database, registry: main.registry), issuer: source, now: now) else { return nil }
        try AccountSettingsRecord.edit(MemoirKey.accountSettings.ref, in: &transaction) { $0.moneyScoredFrom = day }
        return day
      }
    }
  }

  /// Ends on the account's day every pause still open while Hero is on, as when one device's pause arrives after another device turned Hero back on;
  /// how many it ended. The closer calls it before it looks for periods to close.
  @discardableResult
  public func settlePauses() async throws(ModuleChangeError) -> Int {
    let main = stores.main
    let source = issuer
    let now = now()
    let needed = try await call { () async throws(StoreError) in
      try await main.read { transaction in
        try Self.settings(in: transaction).map { ModuleSelection(settings: $0).contains(.hero) } == true && !(try HeroPauses.open(in: transaction)).isEmpty
      }
    }
    guard needed else { return 0 }
    return try await call { () async throws(StoreError) in
      try await main.write { transaction -> Int in
        let read = ReadTransaction(database: transaction.database, registry: main.registry)
        guard let settings = try Self.settings(in: read), ModuleSelection(settings: settings).contains(.hero) else { return 0 }
        let open = try HeroPauses.open(in: transaction)
        guard !open.isEmpty else { return 0 }
        try HeroPauses.end(on: try Self.accountDay(try source.issuer(in: read), zone: try AccountZone.load(in: read), now: now), in: &transaction)
        return open.count
      }
    }
  }

  private static func scoringDay(in transaction: ReadTransaction, issuer source: CommandIssuerSource, now: () -> Date) throws -> LocalDate? {
    guard let settings = try settings(in: transaction), settings.moneyScoredFrom == nil, scoresMoney(ModuleSelection(settings: settings)) else { return nil }
    return try accountDay(try source.issuer(in: transaction), zone: try AccountZone.load(in: transaction), now: now())
  }

  private enum Request {
    case change([MemoirModule: Bool])
    case enforce
  }

  private struct Plan {
    let change: ModuleChange
    let settings: AccountSettingsRecord?
    let fields: [MemoirModule: Bool]
    let issuer: CommandIssuer?

    var needsWrite: Bool {
      !fields.isEmpty || !change.pausedQuests.isEmpty || change.moneyScoredFrom != nil || change.heroPause != nil || change.clearedReader != nil
        || change.activityLeavesICloud
    }
  }

  private func write(_ request: Request) async throws(ModuleChangeError) -> ModuleChange {
    let main = stores.main
    let source = issuer
    let now = now
    return try await call { () async throws(StoreError) in
      try await main.write { transaction in
        let plan = try Self.plan(request, in: ReadTransaction(database: transaction.database, registry: main.registry), issuer: source, now: now)
        if plan.needsWrite { try Self.write(plan, in: &transaction) }
        return plan.change
      }
    }
  }

  /// A vault without settings is refused a change and has nothing to enforce, since every module is on.
  private static func plan(_ request: Request, in transaction: ReadTransaction, issuer source: CommandIssuerSource, now: () -> Date) throws -> Plan {
    let settings = try settings(in: transaction)
    let before = ModuleSelection(settings: settings)
    let target: ModuleSelection
    switch request {
    case .change(let changes):
      guard settings != nil else { throw ModuleChangeError.settingsAbsent }
      target = try before.setting(changes)
    case .enforce:
      target = before
    }
    var fields = [MemoirModule: Bool]()
    if case .change = request, let settings {
      for module in MemoirModule.allCases where settings.isEnabled(module) != target.contains(module) { fields[module] = target.contains(module) }
    }
    let paused = target.contains(.quests) ? [] : try MemoirDerived.quests(in: transaction).filter(\.schedule.active).map(\.id)
    let scoresMoney = settings != nil && settings?.moneyScoredFrom == nil && !scoresMoney(before) && scoresMoney(target)
    let scored = settings?.moneyScoredFrom != nil
    let movesPause = scored && before.contains(.hero) != target.contains(.hero)
    let repairsPause = try scored && !before.contains(.hero) && !target.contains(.hero) && HeroPauses.open(in: transaction).isEmpty
    let issuer = paused.isEmpty && !scoresMoney && !movesPause && !repairsPause ? nil : try source.issuer(in: transaction)
    var day: LocalDate?
    if scoresMoney || movesPause || repairsPause, let issuer { day = try accountDay(issuer, zone: try AccountZone.load(in: transaction), now: now()) }
    var heroPause: HeroPauseChange?
    if movesPause, let day { heroPause = target.contains(.hero) ? .ended(day) : .began(day) }
    if repairsPause, let day {
      let book = try BudgetBook.load(from: transaction)
      heroPause = .began(min(day, BudgetCloseReads.oldestAwaitingStart(book, today: day) ?? day))
    }
    var reader: HealthReaderDesignation?
    var activityLeavesICloud = false
    if !target.contains(.body) {
      reader = try readableReader(in: transaction)
      activityLeavesICloud = try HealthSettings.isActivityOnICloud(in: transaction)
    }
    let change = ModuleChange(
      before: before, after: target, pausedQuests: paused, moneyScoredFrom: scoresMoney ? day : nil, heroPause: heroPause,
      clearedReader: reader, activityLeavesICloud: activityLeavesICloud)
    return Plan(change: change, settings: settings, fields: fields, issuer: issuer)
  }

  private static func write(_ plan: Plan, in transaction: inout WriteTransaction) throws {
    let change = plan.change
    if let settings = plan.settings, !plan.fields.isEmpty || change.moneyScoredFrom != nil {
      var updated = settings
      for (module, enabled) in plan.fields { updated.setModule(module, enabled: enabled) }
      if let day = change.moneyScoredFrom { updated.moneyScoredFrom = day }
      let edited = updated
      try AccountSettingsRecord.edit(MemoirKey.accountSettings.ref, in: &transaction) { $0 = edited }
    }
    if let issuer = plan.issuer {
      for quest in change.pausedQuests {
        try issuer.issue(.questUpdate(QuestUpdate(questId: quest, patch: try QuestSchedulePatch(active: false))), in: &transaction)
      }
    }
    switch change.heroPause {
    case .began(let day)?: try HeroPauses.begin(on: day, in: &transaction)
    case .ended(let day)?: try HeroPauses.end(on: day, in: &transaction)
    case nil: break
    }
    if change.clearedReader != nil { try HealthSettings.clearReader(in: &transaction) }
    if change.activityLeavesICloud { try HealthSettings.setActivityOnICloud(false, in: &transaction) }
  }

  private static func scoresMoney(_ selection: ModuleSelection) -> Bool {
    selection.contains(.hero) && selection.contains(.money)
  }

  /// The zone's date now, or the open day when a backward zone change left it ahead, as replay takes `max(issuedOn, open day)`.
  private static func accountDay(_ issuer: CommandIssuer, zone: AccountZone, now: Date) throws(CalendarError) -> LocalDate {
    guard let millis = Int64(exactly: (now.timeIntervalSince1970 * 1000).rounded(.down)) else { throw .dateOutOfRange }
    let date = try issuer.clock.localDate(at: millis)
    return max(date, zone.openDay ?? date)
  }

  /// A Health settings record this build cannot read is left as it is, so it never blocks a change or the pausing of quests; Activity then reads as
  /// off, and the build that wrote the record clears its reader itself.
  private static func readableReader(in transaction: ReadTransaction) throws(MemoirRecordError) -> HealthReaderDesignation? {
    do {
      return try HealthSettings.designation(in: transaction)
    } catch {
      guard case .unreadable = error else { throw error }
      return nil
    }
  }

  private static func settings(in transaction: ReadTransaction) throws -> AccountSettingsRecord? {
    switch try AccountSettingsRecord.read(key: .accountSettings, in: transaction) {
    case .absent: return nil
    case .unreadable(let reason): throw MemoirRecordError.unreadable(MemoirKey.accountSettings.ref, reason)
    case .readable(let entry): return entry.record
    }
  }

  private func call<T>(_ body: () async throws(StoreError) -> T) async throws(ModuleChangeError) -> T {
    do {
      return try await body()
    } catch {
      throw ModuleChangeError(error)
    }
  }
}
