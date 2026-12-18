import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import AccrueCore

/// A scenario seeded into a fresh in-memory store, as the app opens it.
struct SeededScenario {
  let scenario: AccrueUITestScenario
  let store: VaultStore
  let today: LocalDate

  static func seed(_ scenario: AccrueUITestScenario, storeClock: Date? = nil) async throws -> SeededScenario {
    let store = try AccrueStore.openInMemory(wallClock: { storeClock ?? scenario.anchor })
    try await scenario.seed(store)
    return SeededScenario(scenario: scenario, store: store, today: try scenario.today)
  }

  func expectNothingAfterTheAnchor() async throws {
    let anchorMillis = Int64(scenario.anchor.timeIntervalSince1970 * 1000)
    let expenses = try await store.read { transaction in try ExpenseRecord.listing(in: transaction) }
    let changes = try await store.read { transaction in try ExpenseChangeRecord.listing(in: transaction) }

    #expect(expenses.unreadable == 0 && changes.unreadable == 0)
    #expect(expenses.entries.allSatisfy { $0.record.loggedAtMillis <= anchorMillis && $0.record.occurredOn <= today })
    #expect(changes.entries.allSatisfy { $0.record.atMillis <= anchorMillis })
  }

  /// Each recorded close is what `BudgetCloseReads` gives for the vault without that close, judged on the day it was closed.
  func expectClosesAgreeWithTheRules() async throws {
    let clock = DayClock(timeZone: scenario.timeZone)
    let book = try await store.read { transaction in try BudgetBook.load(from: transaction) }
    let converter = try #require(book.converter)

    for (key, close) in book.closes {
      let budget = try #require(book.liveBudgets(today: today).first { $0.id == key.budget })
      let period = try #require(BudgetPeriod.containing(key.periodStart, of: budget.record.period))
      let logged = book.expenses(of: budget.id, in: period)
      let spend = BudgetSpend.tally(logged) { converter.amount(of: $0, in: budget.currency) }
      let instant = try clock.resolve(minuteOfDay: UITestMoney.closeMinute, on: close.closedOn).instantMillis

      #expect(instant >= (try #require(book.earliestCloseMillis(of: period))))
      #expect(close.closedOn == period.end.adding(days: BudgetThresholds.closeGraceDays + 1))
      #expect(close.spentMinor == spend.spentMinor)
      #expect(close.limitMinor == budget.limitMinor(for: period))
      #expect(close.medianExpenseMinor == BudgetHistory.median(logged.map(\.amountMinor).filter { $0 > 0 }))

      var typical: Int64?
      if budget.record.period == .monthly, case .known(let month, _)? = book.history(of: budget, before: period, today: today)?.typical { typical = month }
      guard let typical, let limit = close.limitMinor, close.spentMinor <= limit else {
        #expect(close.depositedMinor == 0 && close.rate == nil)
        continue
      }
      let reference = min(limit, Int64(Exact.roundHalfUp(Int128(typical) * Int128(SavingsRules.referenceThousandths), 1000)))
      let rate = budget.currency == converter.home ? nil : converter.latestRate(of: budget.currency, onOrBefore: close.closedOn)?.rate
      let left = HomeConverter.convert(MoneyAmount(amountMinor: max(0, reference - close.spentMinor), currency: budget.currency), home: converter.home, rate: rate)
      #expect(close.depositedMinor == (left.minor ?? 0))
      #expect(close.rate == (close.depositedMinor > 0 ? rate : nil))
    }
  }

  func closable(at now: Date) async throws -> [ClosablePeriod] {
    let millis = Int64(now.timeIntervalSince1970 * 1000)
    let moment = EditMoment(instantMillis: millis, today: try DayClock(timeZone: scenario.timeZone).localDate(at: millis))
    return try await store.read { transaction in try BudgetCloseReads.closable(in: transaction, at: moment) }
  }
}
