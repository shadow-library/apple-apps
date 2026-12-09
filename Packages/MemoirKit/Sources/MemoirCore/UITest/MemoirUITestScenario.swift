import Foundation
import ShadowCore
import ShadowStore

public enum MemoirUITestScenarioError: ShadowError {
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
public enum MemoirUITestClock: String, CaseIterable, Sendable {
  case frozen
  case running
}

/// What a scenario's derived record id names: `recordID(_:_:)` gives the same id on every run.
public enum MemoirUITestRecord: String, CaseIterable, Sendable {
  case budget
  case goal
  case preset
  case expense
  case quest
  case journal
  case meal
}

/// The fixed vaults UI tests launch into, each written as its days would have happened, through the typed records and commands, with ids derived from
/// its name and exchange rates written directly. Nothing reads the device's clock, the network or a model.
public enum MemoirUITestScenario: String, CaseIterable, Sendable {
  /// Nothing written: onboarding shows.
  case fresh
  /// Every module on, the euro at home, Home with a limit and a monthly budget in Danish kroner, as onboarding and one budget leave a vault.
  case everythingDefault = "everything-default"
  /// Five closed months with their deposits, a trip in kroner under way, a partial refund, two goals and two categories of the owner's, one essential.
  case moneyHistory = "money-history"
  /// Savings past a goal's target, the goal out of its cooling-off and an expense naming it, so it can be marked bought.
  case goalReady = "goal-ready"
  /// May ended three days and an hour ago, with spending and three closed months before it: Home's May is closable on the first foreground.
  case periodDue = "period-due"
  /// Ten seconds before midnight with quests, an expense, a meal and a journal entry logged today, the clock running into the next day.
  case dayTurn = "day-turn"
  /// A routine quest rescheduled on each of the two days before today, so its cap of two in seven days is reached and today's move needs confirming.
  case rescheduleCap = "reschedule-cap"
  /// A five-day run of two quests that ended seven days ago and nothing since, so the hero is a returner today with its shield on the longer run.
  case returner
  /// Thirty-four days of two quests, all kept, and today's still to do: the hero holds the coins for a cosmetic.
  case veteran
  /// Two years of daily expenses across Home, a kroner budget and five trips, every ended period closed, and three goals.
  case largeVault = "large-vault"

  public static let timeZoneIdentifier = "Europe/Berlin"

  /// The launch instant, in UTC.
  public var anchorText: String {
    switch self {
    case .fresh, .everythingDefault, .moneyHistory, .goalReady, .rescheduleCap, .returner, .veteran, .largeVault: "2026-06-15T08:00:00Z"
    case .periodDue: "2026-06-03T23:00:00Z"
    case .dayTurn: "2026-06-15T21:59:50Z"
    }
  }

  public var anchor: Date {
    guard let date = try? Date(anchorText, strategy: .iso8601) else { preconditionFailure("\(anchorText) is an ISO 8601 instant") }
    return date
  }

  public var clock: MemoirUITestClock {
    self == .dayTurn ? .running : .frozen
  }

  /// The account's zone, in force from its first day; the device runs in it too.
  public var timeZone: TimeZone {
    guard let zone = TimeZone(identifier: Self.timeZoneIdentifier) else { preconditionFailure("\(Self.timeZoneIdentifier) is an IANA zone") }
    return zone
  }

  public func recordID(_ record: MemoirUITestRecord, _ key: String) -> UUID {
    UITestIDs.record(record, key, in: rawValue)
  }

  public static func isSeeded(_ stores: MemoirStores) async throws(MemoirUITestScenarioError) -> Bool {
    do {
      return try await stores.main.read { transaction in
        guard case .absent = try AccountSettingsRecord.read(key: .accountSettings, in: transaction) else { return true }
        return !(try MemoirCommand.listing(in: transaction).entries.isEmpty)
      }
    } catch {
      throw .store(error)
    }
  }

  /// Writes the scenario into an empty vault in one write; a vault already set up is left alone, as `MemoirDemo.seed` leaves it.
  public func seed(_ stores: MemoirStores) async throws(MemoirUITestScenarioError) {
    guard try await !Self.isSeeded(stores) else { return }
    let timeline: UITestTimeline?
    do throws(CalendarError) {
      timeline = try plan()
    } catch {
      throw .clock(error)
    }
    guard let timeline else { return }
    do {
      try await stores.main.write { transaction in try timeline.write(in: &transaction) }
    } catch {
      throw .store(error)
    }
  }

  var today: LocalDate {
    get throws(CalendarError) {
      guard let millis = Int64(exactly: (anchor.timeIntervalSince1970 * 1000).rounded(.down)) else { throw .dateOutOfRange }
      return try IssueClock(timeZone: timeZone).localDate(at: millis)
    }
  }

  func plan() throws(CalendarError) -> UITestTimeline? {
    var timeline = UITestTimeline(clock: IssueClock(timeZone: timeZone), ids: UITestIDs(scenario: rawValue))
    switch self {
    case .fresh: return nil
    case .everythingDefault: try UITestContent.everythingDefault(today: try today, into: &timeline)
    case .moneyHistory: try UITestContent.moneyHistory(today: try today, into: &timeline)
    case .goalReady: try UITestContent.goalReady(today: try today, into: &timeline)
    case .periodDue: try UITestContent.periodDue(today: try today, into: &timeline)
    case .dayTurn: try UITestContent.dayTurn(today: try today, into: &timeline)
    case .rescheduleCap: try UITestQuestContent.rescheduleCap(today: try today, into: &timeline)
    case .returner: try UITestQuestContent.returner(today: try today, into: &timeline)
    case .veteran: try UITestQuestContent.veteran(today: try today, into: &timeline)
    case .largeVault: try UITestLargeVault.plan(today: try today, into: &timeline)
    }
    return timeline
  }
}
