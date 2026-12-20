import Foundation
import ShadowCore
import ShadowStore

public enum AccrueUITestScenarioError: ShadowError {
  case store(StoreError)
  case clock(CalendarError)

  public var code: String {
    switch self {
    case .store(let error): error.code
    case .clock(let error): error.code
    }
  }

  public var errorDescription: String? {
    switch self {
    case .store(let error): error.errorDescription
    case .clock(let error): error.errorDescription
    }
  }
}

/// Whether the app's clock stays at the anchor or runs on from it.
public enum AccrueUITestClock: String, CaseIterable, Sendable {
  case frozen
  case running
}

/// What a scenario's derived record id names: `recordID(_:_:)` gives the same id on every run.
public enum AccrueUITestRecord: String, CaseIterable, Sendable {
  case budget
  case goal
  case preset
  case expense
  case refund
  case subscription
}

/// The fixed vaults UI tests launch into, each written as its days would have happened, through the typed writers, with ids derived from its name. Nothing reads the device's clock, the network or a model.
public enum AccrueUITestScenario: String, CaseIterable, Sendable {
  /// Nothing written: onboarding shows.
  case fresh
  /// Monthly budgets in euros and Danish kroner, as onboarding and one more budget leave a vault.
  case everythingDefault = "everything-default"
  /// Five closed months with their deposits, a trip in kroner under way, a partial refund, two goals, two categories of the
  /// owner's, one essential, and three subscriptions, one of them overdue.
  case moneyHistory = "money-history"
  /// Savings past a goal's target, the goal out of its cooling-off and an expense naming it, so it can be marked bought.
  case goalReady = "goal-ready"
  /// May ended three days and an hour ago, with spending and three closed months before it: May is closable on the first foreground.
  case periodDue = "period-due"
  /// Ten seconds before midnight with an expense logged today, the clock running into the next day.
  case dayTurn = "day-turn"
  /// Two years of daily expenses across a euro budget, a kroner budget and five trips, every ended period closed, and three goals.
  case largeVault = "large-vault"

  public static let timeZoneIdentifier = "Europe/Berlin"

  /// The launch instant, in UTC.
  public var anchorText: String {
    switch self {
    case .fresh, .everythingDefault, .moneyHistory, .goalReady, .largeVault: "2026-06-15T08:00:00Z"
    case .periodDue: "2026-06-03T23:00:00Z"
    case .dayTurn: "2026-06-15T21:59:50Z"
    }
  }

  public var anchor: Date {
    guard let date = try? Date(anchorText, strategy: .iso8601) else { preconditionFailure("\(anchorText) is an ISO 8601 instant") }
    return date
  }

  public var clock: AccrueUITestClock {
    self == .dayTurn ? .running : .frozen
  }

  /// The account's zone, in force from its first day; the device runs in it too.
  public var timeZone: TimeZone {
    guard let zone = TimeZone(identifier: Self.timeZoneIdentifier) else { preconditionFailure("\(Self.timeZoneIdentifier) is an IANA zone") }
    return zone
  }

  public func recordID(_ record: AccrueUITestRecord, _ key: String) -> UUID {
    UITestIDs(scenario: rawValue).record(record, key)
  }

  /// The euro budget every scenario but `fresh` opens with.
  public static let mainBudgetID = BudgetRecord.monthlyID(for: UITestContent.euro)

  public static func isSeeded(_ store: VaultStore) async throws(AccrueUITestScenarioError) -> Bool {
    do {
      return try await store.read { transaction in
        try AccountSettingsRecord.read(key: .accountSettings, in: transaction) != .absent
      }
    } catch {
      throw .store(error)
    }
  }

  /// Writes the scenario into an empty vault in one write; a vault already set up is left alone, as `AccrueDemo.seed` leaves it.
  public func seed(_ store: VaultStore) async throws(AccrueUITestScenarioError) {
    guard try await !Self.isSeeded(store) else { return }
    let timeline: SeedTimeline?
    do throws(CalendarError) {
      timeline = try plan()
    } catch {
      throw .clock(error)
    }
    guard let timeline else { return }
    do {
      try await store.write { transaction in try timeline.write(in: &transaction) }
    } catch {
      throw .store(error)
    }
  }

  var today: LocalDate {
    get throws(CalendarError) {
      guard let millis = Int64(exactly: (anchor.timeIntervalSince1970 * 1000).rounded(.down)) else { throw .dateOutOfRange }
      return try DayClock(timeZone: timeZone).localDate(at: millis)
    }
  }

  func plan() throws(CalendarError) -> SeedTimeline? {
    var timeline = SeedTimeline(clock: DayClock(timeZone: timeZone))
    let ids = UITestIDs(scenario: rawValue)
    switch self {
    case .fresh: return nil
    case .everythingDefault: try UITestContent.everythingDefault(today: try today, ids: ids, into: &timeline)
    case .moneyHistory: try UITestContent.moneyHistory(today: try today, ids: ids, into: &timeline)
    case .goalReady: try UITestContent.goalReady(today: try today, ids: ids, into: &timeline)
    case .periodDue: try UITestContent.periodDue(today: try today, ids: ids, into: &timeline)
    case .dayTurn: try UITestContent.dayTurn(today: try today, ids: ids, into: &timeline)
    case .largeVault: try UITestLargeVault.plan(today: try today, ids: ids, into: &timeline)
    }
    return timeline
  }
}
