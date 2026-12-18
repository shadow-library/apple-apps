import AccrueCore
import Foundation
import ShadowAppShell
import ShadowStore
import Synchronization
import Testing

@testable import Accrue

@MainActor
private final class CloserWorld {
  static let january = LocalDate(isoString: "2026-01-01")!
  static let february = LocalDate(isoString: "2026-02-01")!

  let clock: TestClock
  let opened: AccrueOpenedVault
  let context: AccrueScreenContext
  let closer = BudgetPeriodCloser()

  init(day: Int = 2, minute: Int = 720, spentIn months: [LocalDate] = [february]) async throws {
    let clock = TestClock(day: day, minute: minute)
    self.clock = clock
    opened = try await AccrueVaultOpener.open(
      .inMemory,
      clock: clock.accrue(deviceZone: TestClock.utc) { deadline in
        while clock.now() < deadline { try await Task.sleep(for: .milliseconds(10)) }
      })
    context = AccrueScreenContext(opened)
    let euro = MoneyFixture.euro
    let settings = AccountSettingsRecord(defaultCurrency: euro, enabledCurrencies: [euro], timeZone: "UTC")
    let home = BudgetRecord(id: HomeBudget.id, currency: euro, limitMinor: 100_000, period: .monthly, createdOn: Self.january)
    let expenses = try months.map { month in
      let day = try #require(month.adding(days: 9))
      return ExpenseRecord(
        id: UUID(), amountMinor: 40_000, currency: euro, occurredOn: day, category: MoneyFixture.food,
        loggedAtMillis: try DayClock(timeZone: TestClock.utc).startOfDay(day) + 43_200_000)
    }
    try await context.writer.write { _, transaction in
      _ = try settings.create(in: &transaction)
      _ = try home.create(in: &transaction)
      for expense in expenses { _ = try expense.create(in: &transaction) }
    }
  }

  func stop() {
    closer.follow(nil)
  }

  func close() async {
    closer.follow(opened)
    await closer.phaseChanged(isActive: true)?.value
  }

  func closes() async throws -> [PeriodCloseRecord] {
    try await context.store.read { transaction in try PeriodCloseRecord.listing(in: transaction).entries.map(\.record) }.sorted { $0.periodStart < $1.periodStart }
  }
}

nonisolated private final class WriteGate: Sendable {
  private let state = Mutex((holding: false, released: false))

  var isHolding: Bool { state.withLock { $0.holding } }

  func hold(_ store: VaultStore) -> Task<Void, any Error> {
    Task.detached {
      try await store.write { _ in
        self.state.withLock { $0.holding = true }
        while !self.state.withLock({ $0.released }) { Thread.sleep(forTimeInterval: 0.005) }
      }
    }
  }

  func release() {
    state.withLock { $0.released = true }
  }
}

@MainActor
@Suite("Budget period closer", TestTimeLimit.standard)
struct BudgetPeriodCloserTests {
  @Test("should close every ended period with what it spent, and find nothing left on a later run")
  func shouldCloseEndedPeriods() async throws {
    let world = try await CloserWorld(spentIn: [CloserWorld.february, CloserWorld.january])
    defer { world.stop() }

    await world.close()

    let closes = try await world.closes()
    #expect(closes.map(\.periodStart) == [CloserWorld.january, CloserWorld.february])
    #expect(closes.allSatisfy { $0.budget == HomeBudget.id && $0.close.closedOn == TestClock.day(2) })
    #expect(closes.map(\.close.spentMinor) == [40_000, 40_000] && closes.map(\.close.limitMinor) == [100_000, 100_000])

    await world.closer.request()?.value
    #expect(try await world.closes() == closes)
  }

  @Test("should leave a month nothing was logged in unclosed")
  func shouldLeaveAnEmptyMonth() async throws {
    let world = try await CloserWorld(spentIn: [CloserWorld.february])
    defer { world.stop() }

    await world.close()

    #expect(try await world.closes().map(\.periodStart) == [CloserWorld.february])
  }

  @Test("should never follow or close the demo's vault")
  func shouldSkipTheDemo() async throws {
    let world = try await CloserWorld()
    defer { world.stop() }
    var demo = world.opened
    demo.isDemo = true

    world.closer.follow(demo)

    #expect(!world.closer.isFollowingDays)
    #expect(world.closer.phaseChanged(isActive: true) == nil)
    #expect(world.closer.request() == nil)
    #expect(world.closer.runs == 0)
    #expect(try await world.closes().isEmpty)
  }

  @Test("should let go of the owner's vault when it is handed the demo's")
  func shouldLetGoForTheDemo() async throws {
    let world = try await CloserWorld(day: 0)
    defer { world.stop() }
    await world.close()
    var demo = world.opened
    demo.isDemo = true

    world.closer.follow(demo)

    #expect(!world.closer.isFollowingDays && world.closer.request() == nil)
  }

  @Test("should run only in the foreground, and stop before its next write once the app leaves it")
  func shouldWaitForTheForeground() async throws {
    let world = try await CloserWorld()
    defer { world.stop() }
    world.closer.follow(world.opened)
    try await Task.sleep(for: .milliseconds(300))
    #expect(world.closer.request() == nil && world.closer.runs == 0)
    #expect(try await world.closes().isEmpty)

    let gate = WriteGate()
    let holding = gate.hold(world.context.store)
    try await TestClock.until("the store is held") { gate.isHolding }
    let run = world.closer.phaseChanged(isActive: true)
    try await TestClock.until("the run starts and waits for the store") { world.closer.runs == 1 }
    world.closer.phaseChanged(isActive: false)
    gate.release()
    await run?.value
    try await holding.value
    #expect(try await world.closes().isEmpty)

    await world.closer.phaseChanged(isActive: true)?.value
    #expect(try await world.closes().count == 1)
  }

  @Test("should close when the account's day turns to the first day a period may close")
  func shouldCloseOnADayTurn() async throws {
    let world = try await CloserWorld(day: 1)
    defer { world.stop() }
    await world.close()
    #expect(try await world.closes().isEmpty, "February's grace days have not passed")

    world.clock.set(day: 2, minute: 1)

    try await TestClock.until("February closes on the day turn") { try await world.closes().count == 1 }
  }

  @Test("should run one at a time, requests during a run making exactly one more")
  func shouldSerialiseRuns() async throws {
    let world = try await CloserWorld()
    let closer = BudgetPeriodCloser { _ in AsyncThrowingStream { _ in } }
    defer { closer.follow(nil) }
    closer.follow(world.opened)
    let gate = WriteGate()
    let holding = gate.hold(world.context.store)
    try await TestClock.until("the store is held") { gate.isHolding }
    let run = closer.phaseChanged(isActive: true)
    try await TestClock.until("the first run starts") { closer.runs == 1 }

    let first = closer.request()
    let second = closer.request()
    #expect(first != nil && first == run && second == run, "a request during a run joins it")
    gate.release()
    await run?.value
    try await holding.value

    #expect(closer.runs == 2)
    #expect(try await world.closes().count == 1)
  }

  @Test("should follow the account's days again at the next request after following them failed")
  func shouldFollowAgainAfterAFailure() async throws {
    let world = try await CloserWorld()
    var subscriptions = 0
    let closer = BudgetPeriodCloser { opened in
      subscriptions += 1
      guard subscriptions > 1 else { return AsyncThrowingStream { $0.finish(throwing: StoreError.corruptStore("scripted")) } }
      return AccrueScreenContext(opened).observeToday()
    }
    defer { closer.follow(nil) }

    closer.follow(world.opened)
    try await TestClock.until("following fails") { subscriptions == 1 && !closer.isFollowingDays }
    await closer.phaseChanged(isActive: true)?.value

    #expect(subscriptions == 2 && closer.isFollowingDays)
    #expect(try await world.closes().count == 1)
  }

  @Test("should keep following a vault it already follows")
  func shouldFollowOnce() async throws {
    let world = try await CloserWorld()
    var subscriptions = 0
    let closer = BudgetPeriodCloser { _ in
      subscriptions += 1
      return AsyncThrowingStream { _ in }
    }
    defer { closer.follow(nil) }

    closer.follow(world.opened)
    closer.follow(world.opened)

    #expect(subscriptions == 1 && closer.isFollowingDays)
  }

  @Test("should stop following the vault when it is deleted")
  func shouldStopOnDeletion() async throws {
    let world = try DataWorld()
    defer { world.remove() }
    let opened = try await world.open()
    world.closer.follow(opened)
    world.closer.phaseChanged(isActive: true)

    try await world.deletion().delete()

    #expect(world.vault.opened?.store !== opened.store)
    #expect(world.closer.request() == nil && !world.closer.isFollowingDays, "the deleted vault is no longer followed")
    await world.runtimes.shutDown()
  }
}
