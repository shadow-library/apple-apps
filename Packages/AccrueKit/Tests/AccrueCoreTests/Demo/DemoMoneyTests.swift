import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import AccrueCore

@Suite("Shadow Accrue demo money", TestTimeLimit.standard)
struct DemoMoneyTests {
  private static let zone = TimeZone(identifier: "Europe/Berlin") ?? .gmt
  private static let now = Date(timeIntervalSince1970: 1_795_000_000)
  private static let euro = CurrencyCode("EUR")!

  private struct Seeded {
    let store: VaultStore
    let today: LocalDate
  }

  private static func seeded(now: Date = now, currency: CurrencyCode = euro) async throws -> Seeded {
    let store = try AccrueStore.openInMemory(wallClock: { now })
    try await AccrueDemo.seed(store, now: now, zone: zone, currency: currency)
    return Seeded(store: store, today: try DayClock(timeZone: zone).localDate(at: Int64(now.timeIntervalSince1970 * 1000)))
  }

  private static func closes(_ store: VaultStore) async throws -> [(key: PeriodCloseKey, close: PeriodClose)] {
    try await store.read { transaction in try BudgetBook.load(from: transaction) }.closes.sorted { $0.key.periodStart < $1.key.periodStart }.map { ($0.key, $0.value) }
  }

  @Test("should show the main budget on track with its closed months and a trip in another currency")
  func shouldShowTheBudgets() async throws {
    let seeded = try await Self.seeded()
    let standings = try await MoneyReads.budgetStandings(in: seeded.store, today: seeded.today)

    let main = try #require(standings.standing(of: DemoMoney.mainID))
    #expect(main.limitMinor == DemoMoney.mainLimitMinor)
    #expect(main.pace == .onTrack)
    guard case .known = main.history?.typical else {
      Issue.record("the main budget's typical month is known")
      return
    }
    let trip = try #require(standings.standing(of: DemoMoney.tripID))
    #expect(trip.budget.currency != Self.euro)
    #expect(trip.spend.spentMinor == 640 + 1_850 + 1_490 + 920 + 2_130)
    #expect(trip.pace == .onTrack)
  }

  @Test("should keep three deposits after two calibration months, the first closes depositing nothing")
  func shouldDepositAfterCalibration() async throws {
    let seeded = try await Self.seeded()
    let closes = try await Self.closes(seeded.store)

    #expect(closes.count == 5)
    #expect(closes.map { $0.close.depositedMinor > 0 } == [false, false, true, true, true])
    #expect(closes.allSatisfy { $0.close.limitMinor == DemoMoney.mainLimitMinor && $0.close.currency == Self.euro })
    let overview = try #require(try await SavingsReads.overview(in: seeded.store, today: seeded.today).pot(in: Self.euro))
    #expect(overview.balance.balanceMinor == closes.reduce(0) { $0 + $1.close.depositedMinor })
    #expect(overview.pace.perMonthMinor.map { $0 > 0 } == true)
  }

  @Test("should forecast the goal as arriving on time")
  func shouldForecastTheGoal() async throws {
    let seeded = try await Self.seeded()
    let overview = try #require(try await SavingsReads.overview(in: seeded.store, today: seeded.today).pot(in: Self.euro))
    let forecast = try #require(overview.forecast(of: DemoMoney.goalID))

    guard case .aheadOfTarget(let eta, let target) = forecast.state else {
      Issue.record("the goal is ahead of its target, not \(forecast.state)")
      return
    }
    #expect(eta < target)
    #expect(forecast.shareMinor > 0 && forecast.remainingMinor > 0)
  }

  @Test("should record the partial refund on the expense it returned part of")
  func shouldRefundInPart() async throws {
    let seeded = try await Self.seeded()
    let expense = try #require(
      try await seeded.store.read { transaction in try MoneyBook.load(from: transaction) }.expenses.first { $0.merchant == "Market Hall" && $0.amountMinor == 4_235 - 650 })
    let history = try await MoneyReads.history(of: expense.id, in: seeded.store)

    #expect(history.entries.contains { isRefund($0.action) })
  }

  private func isRefund(_ action: ExpenseHistoryAction) -> Bool {
    guard case .refunded(let from, let to, _) = action else { return false }
    return from == 4_235 && to == 3_585
  }

  @Test("should seed the same money whichever time it is run twice")
  func shouldBeDeterministic() async throws {
    let first = try await Self.seeded()
    let second = try await Self.seeded()

    func summary(_ seeded: Seeded) async throws -> [String] {
      let book = try await seeded.store.read { transaction in try BudgetBook.load(from: transaction) }
      let closes = try await Self.closes(seeded.store).map { "\($0.key.periodStart) \($0.close.depositedMinor) \($0.close.spentMinor)" }
      let expenses = book.assignments.expenses.sorted { $0.id.uuidString < $1.id.uuidString }.map { "\($0.id) \($0.occurredOn) \($0.amountMinor) \($0.currency)" }
      return closes + expenses
    }

    #expect(try await summary(first) == summary(second))
  }

  private static func date(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    return try #require(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)))
  }

  private static func expectCloses(of seeded: Seeded) async throws {
    let book = try await seeded.store.read { transaction in try BudgetBook.load(from: transaction) }
    let main = try #require(book.budgets.budget(DemoMoney.mainID))
    let periods = book.closes.keys.map(\.periodStart).sorted()

    #expect(periods.count == 5)
    for period in periods.dropFirst(2) {
      let close = try #require(book.closes[PeriodCloseKey(budget: DemoMoney.mainID, periodStart: period)])
      let span = try #require(DateSpan.month(of: period))
      let history = try #require(book.history(of: main, before: BudgetPeriod(span: span), today: seeded.today))
      guard case .known(let typical, _) = history.typical else {
        Issue.record("the typical month is known")
        return
      }
      let reference = min(DemoMoney.mainLimitMinor, Int64(Exact.roundHalfUp(Int128(typical) * Int128(SavingsRules.referenceThousandths), 1000)))
      let logged = book.expenses(of: DemoMoney.mainID, in: BudgetPeriod(span: span))
      #expect(close.spentMinor == BudgetSpend.tally(logged).spentMinor)
      #expect(close.medianExpenseMinor == BudgetHistory.median(logged.map(\.amountMinor).filter { $0 > 0 }))
      #expect(close.depositedMinor == max(0, reference - close.spentMinor))
    }
  }

  @Test("should agree with the savings rules on every seeded deposit, whichever day and currency the demo opens in")
  func shouldDepositWhatTheRulesSay() async throws {
    let days = [(2026, 11, 18), (2026, 12, 29), (2027, 1, 1), (2027, 1, 3), (2027, 2, 2), (2027, 2, 28), (2027, 3, 1), (2028, 2, 29), (2027, 5, 31), (2027, 7, 15)]
    for (year, month, day) in days {
      for code in ["EUR", "JPY", "USD", "GBP"] {
        try await Self.expectCloses(of: try await Self.seeded(now: try Self.date(year, month, day), currency: try #require(CurrencyCode(code))))
      }
    }
  }

  @Test("should show three deposits, a forecast and nothing left to close whichever day the demo opens", arguments: Array(0..<45))
  func shouldSeedWhicheverDay(offset: Int) async throws {
    let now = Self.now.addingTimeInterval(Double(offset) * 86_400 - 20 * 86_400)
    let seeded = try await Self.seeded(now: now)
    let book = try await seeded.store.read { transaction in try BudgetBook.load(from: transaction) }
    let overview = try #require(try await SavingsReads.overview(in: seeded.store, today: seeded.today).pot(in: Self.euro))

    let instant = try DayClock(timeZone: Self.zone).resolve(minuteOfDay: 720, on: seeded.today).instantMillis
    #expect(BudgetCloseReads.closable(book, at: EditMoment(instantMillis: instant, today: seeded.today)).isEmpty)
    #expect(book.closes.values.filter { $0.depositedMinor > 0 }.count == 3)
    #expect(overview.forecast(of: DemoMoney.goalID) != nil)
    #expect(overview.pace.perMonthMinor != nil)
  }

  @Test("should show a charge due today, one within the week and one later")
  func shouldShowSubscriptionsDue() async throws {
    let seeded = try await Self.seeded()
    let subscriptions = try await seeded.store.read { transaction in try SubscriptionRecord.listing(in: transaction) }.entries.map(\.record)
    #expect(subscriptions.map { $0.anchorOn.days(since: seeded.today) }.sorted() == [0, 5, 21])
  }

  @Test("should seed the main budget in another currency, the trip apart from it and every expense in one of them")
  func shouldSeedAnotherMainCurrency() async throws {
    for code in ["USD", "GBP", "JPY"] {
      let seeded = try await Self.seeded(currency: try #require(CurrencyCode(code)))
      let book = try await seeded.store.read { transaction in try BudgetBook.load(from: transaction) }

      #expect(book.budgets.budget(DemoMoney.mainID)?.currency.code == code)
      #expect(book.budgets.budget(DemoMoney.tripID).map { $0.currency.code != code } == true)
      #expect(book.assignments.assignments.count == book.assignments.expenses.count)
    }
  }
}
