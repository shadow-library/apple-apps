import Foundation
import ShadowStore

/// A budget as the owner edits it: the limit and the one-off threshold are the latest values, those a staged change will bring, so setting the value in
/// force again withdraws a pending change. `reducesForTrips` is kept only for a monthly budget.
public struct BudgetDraft: Hashable, Sendable {
  public var name: String?
  public var currency: CurrencyCode
  public var limitMinor: Int64?
  public var period: BudgetPeriodKind
  public var oneOffFromMinor: Int64?
  public var reducesForTrips: Bool

  public init(
    name: String? = nil, currency: CurrencyCode, limitMinor: Int64? = nil, period: BudgetPeriodKind, oneOffFromMinor: Int64? = nil, reducesForTrips: Bool = false
  ) {
    self.name = name
    self.currency = currency
    self.limitMinor = limitMinor
    self.period = period
    self.oneOffFromMinor = oneOffFromMinor
    self.reducesForTrips = reducesForTrips
  }

  public init(_ budget: LiveBudget, on today: LocalDate) {
    self.init(
      name: budget.record.name, currency: budget.currency, limitMinor: budget.limitStaging.latest(on: today), period: budget.record.period,
      oneOffFromMinor: budget.oneOffStaging.latest(on: today), reducesForTrips: budget.record.reducesForTrips)
  }
}

/// What an edit of a budget writes, and when its limit and one-off threshold take effect; nil for an amount the edit leaves as it was.
public struct BudgetEditPreview: Hashable, Sendable {
  public let record: BudgetRecord
  public let limit: BudgetStagedChange?
  public let oneOff: BudgetStagedChange?
}

/// The only writer of budgets, in the caller's main-store write. Budgets are settings: no command is issued. `today` is the account's day.
public enum BudgetEdits {
  /// How many days before today a trip may start, so a trip made afterwards cannot take days already spent out of a month about to close.
  public static let tripBackdatingDays = 3

  @discardableResult
  public static func create(_ draft: BudgetDraft, id: UUID, today: LocalDate, in transaction: inout WriteTransaction) throws(FinanceError) -> BudgetRecord {
    guard id != HomeBudget.id else { throw .homeBudgetFixed }
    _ = try ISO4217.exponent(of: draft.currency)
    let name = try requiredName(draft.name)
    guard let limit = draft.limitMinor else { throw .budgetLimitRequired }
    try checkAmount(limit, currency: draft.currency)
    if let threshold = draft.oneOffFromMinor { try checkAmount(threshold, currency: draft.currency) }
    try checkDates(draft.period)
    try checkStart(draft.period, today: today)
    guard case .absent = try reading(id, in: transaction) else { throw .budgetExists(id) }
    if case .trip = draft.period { try checkTripDays(from: nil, to: draft.period, closes: try closeState(today: today, in: transaction)) }
    try HomeBudget.ensure(on: today, in: &transaction)
    try checkConflicts(of: id, currency: draft.currency, period: draft.period, in: transaction)
    let record = BudgetRecord(
      id: id, name: name, currency: draft.currency, limitMinor: limit, period: draft.period, oneOffFromMinor: draft.oneOffFromMinor, createdOn: today,
      reducesForTrips: draft.period == .monthly && draft.reducesForTrips)
    try written { () throws(MemoirRecordError) in try record.create(in: &transaction) }
    return record
  }

  /// `nil`, writing nothing, when the change moves nothing. Home keeps its name, currency and period; another budget keeps its currency and kind.
  @discardableResult
  public static func update(_ id: UUID, today: LocalDate, in transaction: inout WriteTransaction, _ change: (inout BudgetDraft) -> Void) throws(FinanceError)
    -> BudgetRecord?
  {
    if id == HomeBudget.id { try HomeBudget.ensure(on: today, in: &transaction) }
    let current = try present(id, in: transaction)
    let budget = LiveBudget(record: current, settings: current.isHome ? try FinanceLedger.settings(in: transaction) : nil)
    let opening = BudgetDraft(budget, on: today)
    var draft = opening
    change(&draft)
    let readsCloses = draft.limitMinor != opening.limitMinor || draft.period != opening.period || draft.reducesForTrips != opening.reducesForTrips
    let closes = readsCloses ? try closeState(today: today, in: transaction) : .none
    guard let outcome = try preview(draft, of: budget, today: today, closes: closes) else { return nil }
    if outcome.record.period != current.period { try checkConflicts(of: id, currency: current.currency, period: outcome.record.period, in: transaction) }
    let edited = outcome.record
    try written { () throws(MemoirRecordError) in try BudgetRecord.edit(id: id, in: &transaction) { $0 = edited } }
    return edited
  }

  /// What `update` would write for `draft`, without reading the store: the record, and when the limit and the one-off threshold take effect. Refuses
  /// as `update` does, except for the clashes with other budgets, which only the store can tell, and with the closes as `closes` gives them
  /// (`BudgetCloseReads.state`): a limit change, or turning the reduction for trips on or off, that would change the limit of an ended period still to be
  /// judged (`limitFixedUntilClosed`), a trip end moved across a settled period (`tripDaysClosed`), and trip dates moved over a month a budget reducing
  /// for trips measures (`checkTripDays`). Nil when the draft moves nothing; a trip ignores `reducesForTrips`.
  public static func preview(_ draft: BudgetDraft, of budget: LiveBudget, today: LocalDate, closes: BudgetCloseState) throws(FinanceError) -> BudgetEditPreview? {
    let current = budget.record
    let opening = BudgetDraft(budget, on: today)
    guard draft != opening else { return nil }
    if current.isHome, draft.name != opening.name || draft.currency != opening.currency || draft.period != opening.period { throw .homeBudgetFixed }
    guard draft.currency == opening.currency else { throw .budgetFieldFixed(BudgetField.currency.rawValue) }
    var updated = current
    if !current.isHome { updated.name = try requiredName(draft.name) }
    if draft.period != opening.period {
      try checkPeriodMove(from: opening.period, to: draft.period, today: today)
      try checkTripEnd(of: budget.id, from: opening.period, to: draft.period, closes: closes)
      try checkTripDays(from: opening.period, to: draft.period, closes: closes)
      updated.period = draft.period
    }
    var limitChange: BudgetStagedChange?
    if draft.limitMinor != opening.limitMinor {
      guard let limit = draft.limitMinor else { throw .budgetLimitRequired }
      try checkAmount(limit, currency: budget.currency)
      let staging: BudgetStaging
      switch updated.period {
      case .monthly: staging = try budget.limitStaging.monthlyLimit(to: limit, today: today)
      case .trip(let from, _): staging = try budget.limitStaging.tripLimit(to: limit, startingOn: from, today: today)
      }
      for period in closes.awaiting[budget.id] ?? [] where staging.value(on: period.end) != budget.limitStaging.value(on: period.end) {
        throw .limitFixedUntilClosed(periodStart: period.start)
      }
      updated.limitMinor = staging.base
      updated.stagedLimit = staging.staged
      limitChange = BudgetStagedChange(from: budget.limitStaging, to: staging, today: today)
    }
    if draft.reducesForTrips != opening.reducesForTrips, current.period == .monthly {
      for period in closes.awaiting[budget.id] ?? [] where closes.awaitingTripDays[period.start, default: 0] > 0 {
        throw .limitFixedUntilClosed(periodStart: period.start)
      }
      updated.reducesForTrips = draft.reducesForTrips
    }
    var oneOffChange: BudgetStagedChange?
    if draft.oneOffFromMinor != opening.oneOffFromMinor {
      if let threshold = draft.oneOffFromMinor { try checkAmount(threshold, currency: budget.currency) }
      let staging = try budget.oneOffStaging.oneOff(to: draft.oneOffFromMinor, today: today)
      updated.oneOffFromMinor = staging.base
      updated.stagedOneOff = staging.staged
      oneOffChange = BudgetStagedChange(from: budget.oneOffStaging, to: staging, today: today)
    }
    guard updated != current else { return nil }
    return BudgetEditPreview(record: updated, limit: limitChange, oneOff: oneOffChange)
  }

  /// Expenses and subscriptions that named the budget count by the assignment rule again; nothing else is written. Refused as `previewDelete` says.
  public static func delete(_ id: UUID, today: LocalDate, in transaction: inout WriteTransaction) throws(FinanceError) {
    guard id != HomeBudget.id else { throw .homeBudgetFixed }
    let current = try present(id, in: transaction)
    if case .trip = current.period { try checkTripDays(from: current.period, to: nil, closes: try closeState(today: today, in: transaction)) }
    try written { () throws(MemoirRecordError) in _ = try BudgetRecord.remove(BudgetRecord.ref(id), in: &transaction) }
  }

  /// Why `delete` would refuse `budget`, without reading the store: Home is never deleted, and a trip keeps its days in every month a budget reducing for
  /// trips measures (`checkTripDays`).
  public static func previewDelete(_ budget: LiveBudget, closes: BudgetCloseState) throws(FinanceError) {
    guard !budget.isHome else { throw .homeBudgetFixed }
    try checkTripDays(from: budget.record.period, to: nil, closes: closes)
  }

  /// A trip's days shrink the limit of every month a budget reducing for trips measures, so creating, moving or deleting a trip may not add or take away
  /// a day of a month such a budget has settled (`tripDaysClosed`) or still waits to close (`limitFixedUntilClosed`, D1). `nil` is no trip.
  public static func checkTripDays(from old: BudgetPeriodKind?, to new: BudgetPeriodKind?, closes: BudgetCloseState) throws(FinanceError) {
    for start in closes.settledReducedMonths.union(closes.awaitingReducedMonths).sorted() {
      guard let month = DateSpan.month(of: start) else { throw .dateOutOfRange }
      guard tripDays(of: old, in: month) != tripDays(of: new, in: month) else { continue }
      throw closes.settledReducedMonths.contains(start) ? .tripDaysClosed(periodStart: start) : .limitFixedUntilClosed(periodStart: start)
    }
  }

  private static func tripDays(of period: BudgetPeriodKind?, in month: DateSpan) -> DateSpan? {
    guard case .trip(let from, let through)? = period else { return nil }
    return DateSpan(start: max(from, month.start), end: min(through, month.end))
  }

  private static func requiredName(_ name: String?) throws(FinanceError) -> String {
    guard let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { throw .budgetNameRequired }
    return trimmed
  }

  private static func checkAmount(_ amount: Int64, currency: CurrencyCode) throws(FinanceError) {
    guard amount >= 0 else { throw .negativeLimit(amount) }
    try AmountLimits.check(amount, currency: currency, requiresPositive: false)
  }

  private static func checkDates(_ period: BudgetPeriodKind) throws(FinanceError) {
    guard case .trip(let from, let through) = period else { return }
    guard from <= through else { throw .invalidTripDates }
  }

  private static func checkPeriodMove(from opening: BudgetPeriodKind, to period: BudgetPeriodKind, today: LocalDate) throws(FinanceError) {
    guard case .trip(let start, _) = opening, case .trip(let from, _) = period else { throw .budgetFieldFixed(BudgetField.period.rawValue) }
    try checkDates(period)
    if today >= start, from != start { throw .tripStartFixed }
    if from != start { try checkStart(period, today: today) }
  }

  /// The days a trip's end moves over leave or join the trip, so none may lie in a settled month, and a settled trip keeps its end.
  private static func checkTripEnd(of id: UUID, from opening: BudgetPeriodKind, to period: BudgetPeriodKind, closes: BudgetCloseState) throws(FinanceError) {
    guard case .trip(let start, let end) = opening, case .trip(_, let through) = period, through != end else { return }
    if closes.settled.contains(MoneyCloseKey(budget: id, periodStart: start)) { throw .tripDaysClosed(periodStart: start) }
    guard let first = min(end, through).adding(days: 1), var month = DateSpan.month(of: first)?.start else { throw .dateOutOfRange }
    let last = max(end, through)
    while month <= last {
      if closes.settledMonths.contains(month) { throw .tripDaysClosed(periodStart: month) }
      guard let next = month.adding(months: 1) else { throw .dateOutOfRange }
      month = next
    }
  }

  private static func closeState(today: LocalDate, in transaction: borrowing WriteTransaction) throws(FinanceError) -> BudgetCloseState {
    do throws(MemoirReadError) {
      let book = try BudgetBook.load(from: ReadTransaction(database: transaction.database, registry: MemoirSchema.mainRegistry))
      guard let start = book.startMillis(of: today) else { throw .finance(.dateOutOfRange) }
      return BudgetCloseReads.state(book, today: today, nowMillis: start)
    } catch {
      switch error {
      case .finance(let finance): throw finance
      case .store(let store): throw FinanceError(store)
      case .invalidPage: throw .store(error.code)
      }
    }
  }

  private static func checkStart(_ period: BudgetPeriodKind, today: LocalDate) throws(FinanceError) {
    guard case .trip(let from, _) = period else { return }
    guard let earliest = today.adding(days: -tripBackdatingDays) else { throw .dateOutOfRange }
    guard from >= earliest else { throw .tripStartTooEarly(earliest: earliest) }
  }

  private static func checkConflicts(of id: UUID, currency: CurrencyCode, period: BudgetPeriodKind, in transaction: borrowing WriteTransaction) throws(FinanceError) {
    for other in try Budgets.live(in: transaction).live where other.id != id {
      switch (period, other.record.period) {
      case (.monthly, .monthly) where other.currency == currency:
        throw .currencyTaken(currency)
      case (.trip(let from, let through), .trip(let otherFrom, let otherThrough)) where from <= otherThrough && otherFrom <= through:
        throw .tripsOverlap(other.id)
      default:
        continue
      }
    }
  }

  private static func present(_ id: UUID, in transaction: borrowing WriteTransaction) throws(FinanceError) -> BudgetRecord {
    switch try reading(id, in: transaction) {
    case .readable(let entry) where !entry.isRemoved || entry.record.isHome: return entry.record
    case .readable, .absent: throw .budgetAbsent(id)
    case .unreadable: throw .unreadable(BudgetRecord.ref(id))
    }
  }

  private static func reading(_ id: UUID, in transaction: borrowing WriteTransaction) throws(FinanceError) -> MemoirReading<MemoirEntry<BudgetRecord>> {
    do throws(StoreError) {
      return try BudgetRecord.read(id: id, in: transaction)
    } catch {
      throw FinanceError(error)
    }
  }

  private static func written(_ body: () throws(MemoirRecordError) -> Void) throws(FinanceError) {
    do throws(MemoirRecordError) {
      try body()
    } catch {
      throw FinanceError(error)
    }
  }
}
