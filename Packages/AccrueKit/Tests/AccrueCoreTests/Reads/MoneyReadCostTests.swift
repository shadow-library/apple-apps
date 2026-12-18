import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import AccrueCore

#if DEBUG
  private let isRelease = false
#else
  private let isRelease = true
#endif

/// About 55 ms on an M-series Mac in an optimised build; the budget leaves room for a slower machine and suites running alongside.
private let moneyBookBudget = Duration.milliseconds(250)

private struct MoneyReadTimes {
  var moneyBook = Duration.seconds(Int64.max)
  var budgetBook = Duration.seconds(Int64.max)
  var savingsBook = Duration.seconds(Int64.max)
  var periodEntry = Duration.seconds(Int64.max)
  var periodReentry = Duration.seconds(Int64.max)
}

@Suite("Shadow Accrue money read cost", .serialized, TestTimeLimit.property)
struct MoneyReadCostTests {
  private static let rounds = 5

  /// Each read but the re-entry follows a commit, as an observation's read does.
  private static func measure(_ seeded: SeededScenario) async throws -> MoneyReadTimes {
    let clock = ContinuousClock()
    var times = MoneyReadTimes()
    var commits = 0
    func commit() async throws {
      commits += 1
      let goal = SavingsFixture.goal(900 + commits, target: 1_000, rank: "V", createdOn: "2026-05-01")
      _ = try await seeded.store.write { transaction in try goal.create(in: &transaction) }
    }
    func entry() async throws -> Duration {
      let started = clock.now
      var periods = MoneyReads.observePeriod(in: seeded.store, range: .month, anchor: nil, today: seeded.today).makeAsyncIterator()
      _ = try await periods.next()
      return clock.now - started
    }
    for _ in 0..<rounds {
      try await commit()
      var started = clock.now
      _ = try await seeded.store.read { transaction in try MoneyBook.load(from: transaction) }
      times.moneyBook = min(times.moneyBook, clock.now - started)
      try await commit()
      started = clock.now
      _ = try await seeded.store.read { transaction in try BudgetBook.load(from: transaction) }
      times.budgetBook = min(times.budgetBook, clock.now - started)
      try await commit()
      started = clock.now
      _ = try await seeded.store.read { transaction in try SavingsBook.load(from: transaction) }
      times.savingsBook = min(times.savingsBook, clock.now - started)
      try await commit()
      times.periodEntry = min(times.periodEntry, try await entry())
      times.periodReentry = min(times.periodReentry, try await entry())
    }
    return times
  }

  @Test(.enabled(if: isRelease, "a time budget holds only for an optimised build: swift test -c release -Xswiftc -enable-testing"))
  func shouldReadTheLargeVaultsMoneyWithinItsBudgetAndShareItOnReentry() async throws {
    let seeded = try await SeededScenario.seed(.largeVault)
    let times = try await Self.measure(seeded)
    #expect(times.moneyBook < moneyBookBudget, "the money book took \(times.moneyBook)")
    #expect(times.periodReentry * 10 < times.periodEntry, "a re-entry with no commit (\(times.periodReentry)) reads the shared books (\(times.periodEntry))")
  }
}
