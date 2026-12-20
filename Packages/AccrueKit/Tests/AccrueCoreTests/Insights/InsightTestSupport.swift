import Foundation
import ShadowAI
import ShadowCore
import ShadowStore
import ShadowTestSupport
import Synchronization
import Testing

@testable import AccrueCore
@testable import ShadowJobs

struct InsightCredentials: ModelCredentialSource {
  let origin: URL

  func credential(for provider: ModelProviderKind) async -> ProviderCredential? {
    ProviderCredential(origin: origin, secret: "sk-test")
  }
}

/// Hands out the queued routers one per call, then the standing one.
final class RouterQueue: Sendable {
  private let standing: TaskRouter
  private let queued = Mutex<[TaskRouter]>([])

  init(_ standing: TaskRouter) {
    self.standing = standing
  }

  func enqueue(_ routers: [TaskRouter]) {
    queued.withLock { $0 += routers }
  }

  func next() -> TaskRouter {
    queued.withLock { $0.isEmpty ? standing : $0.removeFirst() }
  }
}

/// Crashes the runner once, at `point`.
func crashing(once point: AttemptRunner.Faults.Point) -> AttemptRunner.Faults {
  let fired = Mutex(false)
  return AttemptRunner.Faults { candidate in
    candidate == point
      && fired.withLock { fired in
        defer { fired = true }
        return !fired
      }
  }
}

struct InsightHarness {
  static let origin: URL = {
    guard let url = URL(string: "https://api.example.com") else { preconditionFailure("a valid origin") }
    return url
  }()
  static let host = "api.example.com"
  static let trip = AccrueStoreFixture.uuid("0190f3a0-0000-7000-8000-0000000000c1")
  static let subscription = AccrueStoreFixture.uuid("0190f3a0-0000-7000-8000-0000000000c2")
  static let goal = AccrueStoreFixture.uuid("0190f3a0-0000-7000-8000-0000000000c3")
  static let receipt = AccrueStoreFixture.uuid("0190f3a0-0000-7000-8000-0000000000c4")
  static let expenseNote = "birthday present for my sister, she must not know"
  static let subscriptionNote = "shared with the flat upstairs"

  static func day(_ text: String, plus days: Int = 0) -> LocalDate {
    guard let date = LocalDate(isoString: text)?.adding(days: days) else { preconditionFailure("\(text) plus \(days) days is a date") }
    return date
  }

  static let otherOrigin: URL = {
    guard let url = URL(string: "https://other.example.com") else { preconditionFailure("a valid origin") }
    return url
  }()

  let store: VaultStore
  let provider: ScriptedModelProvider
  let routers: RouterQueue
  let clock: AccrueTestClock
  let budget: Int
  let engine: InsightEngine

  init(budget: Int = InsightAssembler.defaultBudget, limits: SpendLimits = .init(), faults: AttemptRunner.Faults = .none) throws {
    let store = try AccrueStore.openInMemory()
    let provider = ScriptedModelProvider()
    let routers = RouterQueue(Self.router(Self.origin, provider: provider, store: store, limits: limits))
    self.store = store
    self.provider = provider
    self.routers = routers
    self.budget = budget
    clock = AccrueTestClock()
    engine = Self.engine(store: store, routers: routers, clock: clock, budget: budget, faults: faults)
  }

  static func router(_ origin: URL, provider: ScriptedModelProvider, store: VaultStore, limits: SpendLimits = .init()) -> TaskRouter {
    TaskRouter(
      configuration: TaskRouterConfiguration(provider: .anthropic, spendLimits: limits), anthropic: ProviderBinding(origin: origin, provider: provider),
      credentials: InsightCredentials(origin: origin), store: store, requestGuard: { _ in nil })
  }

  private static func engine(
    store: VaultStore, routers: RouterQueue, clock: AccrueTestClock, budget: Int, faults: AttemptRunner.Faults
  ) -> InsightEngine {
    let leases = LeaseClock(trusted: nil, device: clock.function)
    let runner = AttemptRunner(store: store, clock: leases, timing: .standard, faults: faults)
    return InsightEngine(store: store, router: { routers.next() }, clock: leases, runner: runner, pace: .steady, budget: budget)
  }

  /// Another process on the same vault, after this one ended.
  func relaunched() -> InsightEngine {
    clock.advance(seconds: 5)
    return Self.engine(store: store, routers: routers, clock: clock, budget: budget, faults: .none)
  }

  func grant() async throws {
    try await store.write { transaction in
      try AIConsent.decide(
        .granted, provider: Self.host, dataClass: InsightConsent.call.dataClass, summary: InsightConsent.call.disclosure, atMillis: 1, in: &transaction)
    }
  }

  /// A euro budget of 1,000 with 20.00 spent, a euro trip, a monthly plan in dollars, a goal, a dollar expense no budget counts and an expense with a
  /// merchant, a note and a receipt.
  static func records() throws -> [any AccrueRecord] {
    let eur = MoneyReadsFixture.currency("EUR")
    var lunch = MoneyReadsFixture.expense(1, 2_000, "EUR", on: "2026-11-20", category: "pets", merchant: "Corner Shop", note: expenseNote)
    lunch.receipt = receipt
    return [
      AccountSettingsRecord(), MoneyReadsFixture.main(limitMinor: 100_000), ExpenseCategoryRecord(key: MoneyReadsFixture.category("pets"), label: "Cat things"),
      BudgetRecord(
        id: trip, name: "Lisbon", currency: eur, limitMinor: 50_000, period: .trip(from: day("2026-11-25"), through: day("2026-11-28")), createdOn: day("2026-11-01")),
      SubscriptionRecord(
        id: subscription, name: "Films", note: subscriptionNote, amountMinor: 1_499, currency: MoneyReadsFixture.currency("USD"), frequency: .known(.monthly), billingDay: 24,
        anchorOn: day("2026-11-24"), category: MoneyReadsFixture.category("subs")),
      SavingsGoalRecord(
        id: goal, name: "Bike", symbol: "bicycle", targetMinor: 90_000, currency: eur, targetDate: day("2027-03-01"), rank: try #require(ListRank("V")),
        createdOn: day("2026-11-01")),
      lunch, MoneyReadsFixture.expense(2, 1_250, "USD", on: "2026-11-19"),
    ]
  }

  func seed() async throws {
    try await MoneyReadsFixture.seed(store, try Self.records())
  }

  static func reply(answer: String = "Eating out rose in the last week.", suggestions: [[String: String]] = [], note: String? = nil) -> String {
    let encoded = suggestions.map { suggestion in
      "{" + suggestion.sorted { $0.key < $1.key }.map { "\"\($0.key)\":\"\($0.value)\"" }.joined(separator: ",") + "}"
    }
    let limitation = note.map { "\"\($0)\"" } ?? "null"
    return #"{"answer":"\#(answer)","patterns":["Most of it falls on Fridays."],"suggestions":[\#(encoded.joined(separator: ","))],"limitationNote":\#(limitation)}"#
  }

  var sentPrompts: [String] { provider.requests.map { $0.messages.map(\.text).joined(separator: "\n") } }

  func results() async throws -> [InsightRecord] {
    try await InsightResults.listing(in: store)
  }

  func snapshot(_ job: EntityRef) async throws -> JobSnapshot? {
    try await store.read { transaction in try JobSnapshot.load(job, in: transaction) }
  }
}

extension InsightDue {
  var handle: AttemptHandle? {
    guard case .started(let handle) = self else { return nil }
    return handle
  }

  var label: String {
    switch self {
    case .notScheduled: "notScheduled"
    case .waitingForConsent: "waitingForConsent"
    case .waitingForSpend: "waitingForSpend"
    case .started: "started"
    case .running: "running"
    case .succeeded: "succeeded"
    case .cancelled: "cancelled"
    case .failed(_, let code): "failed:\(code)"
    }
  }
}
