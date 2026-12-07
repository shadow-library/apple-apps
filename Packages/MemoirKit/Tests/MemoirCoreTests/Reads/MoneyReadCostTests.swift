import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import MemoirCore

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

@Suite("Memoir money read cost", .serialized, TestTimeLimit.property)
struct MoneyReadCostTests {
  private static let rounds = 5

  /// Each read but the re-entry follows a commit that touches no money record, as an observation's read does.
  private static func measure(_ seeded: SeededScenario) async throws -> MoneyReadTimes {
    let clock = ContinuousClock()
    let main = seeded.stores.main
    var times = MoneyReadTimes()
    var quests = 0
    func commit() async throws {
      quests += 1
      let quest = QuestRecord(id: MemoirStoreFixture.uuid(String(format: "0190f3a0-0000-7000-8000-0000000c%04x", quests)), name: "Quest \(quests)")
      _ = try await main.write { transaction in try quest.create(in: &transaction) }
    }
    func entry() async throws -> Duration {
      let started = clock.now
      var periods = MoneyReads.observePeriod(in: seeded.stores, range: .month, anchor: nil, today: seeded.today).makeAsyncIterator()
      _ = try await periods.next()
      return clock.now - started
    }
    for _ in 0..<rounds {
      try await commit()
      var started = clock.now
      _ = try await main.read { transaction in try MoneyBook.load(from: transaction) }
      times.moneyBook = min(times.moneyBook, clock.now - started)
      try await commit()
      started = clock.now
      _ = try await main.read { transaction in try BudgetBook.load(from: transaction) }
      times.budgetBook = min(times.budgetBook, clock.now - started)
      try await commit()
      started = clock.now
      _ = try await main.read { transaction in try SavingsBook.load(from: transaction) }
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
