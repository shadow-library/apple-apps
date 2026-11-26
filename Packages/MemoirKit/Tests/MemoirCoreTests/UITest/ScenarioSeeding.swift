import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import MemoirCore

/// A scenario seeded into fresh in-memory stores whose projection is brought up to the anchor, as the app opens them.
struct SeededScenario {
  let scenario: MemoirUITestScenario
  let stores: MemoirStores
  let today: LocalDate

  static func seed(_ scenario: MemoirUITestScenario, storeClock: Date? = nil) async throws -> SeededScenario {
    let now = scenario.anchor
    let zone = scenario.timeZone
    let reconciler = try MemoirReconciler(appVersion: "1", now: { now }, deviceZone: { zone })
    let stores = try MemoirStores.openInMemory(wallClock: { storeClock ?? now }, projection: reconciler)
    try await scenario.seed(stores)
    try await reconciler.refresh(stores.main)
    return SeededScenario(scenario: scenario, stores: stores, today: try scenario.today)
  }

  var issuer: CommandIssuer {
    let now = scenario.anchor
    return CommandIssuer(clock: IssueClock(timeZone: scenario.timeZone), wallClock: { now })
  }

  func replayed() async throws -> ReplayState {
    Replay.run(try await stores.main.read { transaction in try Replay.commands(in: transaction) })
  }

  func expectCleanReplay() async throws {
    let state = try await replayed()
    let commands = try await stores.main.read { transaction in try MemoirCommand.listing(in: transaction).entries.map(\.record) }
    let anchorMillis = Int64(scenario.anchor.timeIntervalSince1970 * 1000)

    #expect(!commands.isEmpty)
    #expect(state.halt == nil)
    #expect(state.outcomes.count == commands.count)
    #expect(state.outcomes.values.allSatisfy { $0 == .applied }, "\(state.outcomes.values.filter { $0 != .applied })")
    #expect(commands.allSatisfy { $0.instantMillis <= anchorMillis })
  }

  /// Every seeded close agrees with what `BudgetCloseReads` would have judged: its spending, median and limit, its outcome over the covered days and
  /// typical month, and its deposit from the reference, converted at the budget currency's newest rate on the close day.
  func expectClosesAgreeWithTheRules() async throws {
    let book = try await stores.main.read { transaction in try BudgetBook.load(from: transaction) }
    let closes = try await replayed().money.closes
    let converter = try #require(book.converter)

    #expect(Set(closes.keys) == Set(book.deposits.keys))
    for (key, deposit) in book.deposits {
      let budget = try #require(book.liveBudgets(today: today).first { $0.id == key.budget })
      let period = try #require(BudgetPeriod.containing(key.periodStart, of: budget.record.period))
      let logged = book.expenses(of: budget.id, in: period)
      let spend = BudgetSpend.tally(logged) { converter.amount(of: $0, in: budget.currency) }
      let close = try #require(closes[key])
      var typical: Int64?
      if budget.record.period == .monthly, case .known(let month, _)? = book.history(of: budget, before: period, today: today)?.typical { typical = month }
      let coverage = LoggingCoverage.of(period, today: deposit.closedOn, covered: book.coveredDays)

      #expect(deposit.spentMinor == spend.spentMinor)
      #expect(deposit.limitMinor == budget.limitMinor(for: period))
      #expect(deposit.medianExpenseMinor == BudgetHistory.median(logged.map(\.amountMinor).filter { $0 > 0 }))
      #expect(deposit.closedOn == period.end.adding(days: BudgetThresholds.closeGraceDays + 1))
      #expect(
        close.outcome
          == BudgetCloseReads.outcome(
            spentMinor: spend.spentMinor, limitMinor: deposit.limitMinor ?? 0, coverage: coverage, typicalMonthMinor: typical, drewOnSavings: spend.drewOnSavings))
      #expect(close.outcome != .unscored)
      #expect(close.deposited == (deposit.amountMinor > 0))
      guard let typical, close.outcome == .within || close.outcome == .withinTypical, let limit = deposit.limitMinor else {
        #expect(deposit.amountMinor == 0)
        continue
      }
      let reference = min(limit, Int64(Exact.roundHalfUp(Int128(typical) * Int128(SavingsRules.referenceThousandths), 1000)))
      let rate = budget.currency == converter.home ? nil : converter.latestRate(of: budget.currency, onOrBefore: deposit.closedOn)?.rate
      let left = HomeConverter.convert(MoneyAmount(amountMinor: max(0, reference - deposit.spentMinor), currency: budget.currency), home: converter.home, rate: rate)
      #expect(deposit.amountMinor == (left.minor ?? 0))
      #expect(deposit.rate == (deposit.amountMinor > 0 ? rate : nil))
    }
  }

  func closable(at now: Date) async throws -> [ClosablePeriod] {
    let clock = IssueClock(timeZone: scenario.timeZone)
    return try await BudgetCloseReads.closable(in: stores, today: try clock.localDate(at: Int64(now.timeIntervalSince1970 * 1000)), now: now)
  }
}
