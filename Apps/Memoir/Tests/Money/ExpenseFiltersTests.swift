import Foundation
import MemoirCore
import ShadowAppShell
import ShadowStore
import Testing

@testable import Memoir

@MainActor
@Suite("Expense filters", TestTimeLimit.standard)
struct ExpenseFiltersTests {
  private static func thisMonth() throws -> DateSpan {
    try #require(DateSpan.month(of: TestClock.day0))
  }

  /// A euro lunch and a krone train this month, and a euro dinner last month.
  private static func seeded() async throws -> MemoirScreenContext {
    let context = try await MoneyFixture.context()
    try await MoneyFixture.expense(context, 1_200, note: "Lunch")
    try await MoneyFixture.expense(context, 29_900, MoneyFixture.krone, category: MoneyFixture.transport, note: "Train")
    try await MoneyFixture.expense(context, 4_000, on: TestClock.day(-10), note: "Dinner")
    return context
  }

  @Test("should list what the filter admits and show each filter as a chip that removes it")
  func editsFiltersAsChips() async throws {
    let context = try await Self.seeded()
    let list = ExpenseListModel(context: context, scope: ExpenseListScope(filter: ExpenseFilter(dates: .span(try Self.thisMonth()))))
    let running = Task { await list.run() }
    defer { running.cancel() }

    _ = try await MoneyFixture.loaded(list.options, "the filter options") { $0 != nil }
    let month = try await MoneyFixture.loaded(list.listing, "this month") { $0.rows.total == 2 }
    #expect(month.summary.currencies.map(\.totalMinor).sorted() == [1_200, 29_900])
    #expect(list.chips(locale: MoneyFixture.english).map(\.title) == ["This month"])

    list.filter.currencies = [MoneyFixture.krone]
    list.filter.amount = ExpenseAmountBound(currency: MoneyFixture.krone, comparison: .atLeast, minor: 10_000)
    list.filter.kinds = [.oneTime]
    let krone = try await MoneyFixture.loaded(list.listing, "the krone train") { $0.rows.total == 1 }
    #expect(krone.rows.items.first?.expense.note == "Train")
    let chips = list.chips(locale: MoneyFixture.english)
    #expect(chips.map(\.key) == [.dates, .currency(MoneyFixture.krone), .amount, .kind(.oneTime)], "in the order the Filters sheet lists them")
    #expect(chips.map(\.title) == ["This month", "NOK", "At least \(MoneyText.formatted(10_000, MoneyFixture.krone, locale: MoneyFixture.english))", "One-time"])
    #expect(Set(chips.map(\.identifier)).count == chips.count)

    list.remove(.currency(MoneyFixture.krone))
    list.remove(.amount)
    #expect(list.filter == ExpenseFilter(dates: .span(try Self.thisMonth()), kinds: [.oneTime]))
    _ = try await MoneyFixture.loaded(list.listing, "both again") { $0.rows.total == 2 }

    list.clearFilters()
    #expect(list.filter == ExpenseFilter(dates: .span(try Self.thisMonth())), "clearing keeps the dates the list is of")
    list.remove(.dates)
    let everything = try await MoneyFixture.loaded(list.listing, "every day") { $0.rows.total == 3 }
    #expect(everything.sections.count == 2, "a header for today and one for the day of the dinner")
    #expect(list.chips(locale: MoneyFixture.english).isEmpty)
  }

  @Test("should sort by size within each currency and say so in the headers")
  func sortsLargestWithinCurrencies() async throws {
    let context = try await Self.seeded()
    let list = ExpenseListModel(context: context)
    let running = Task { await list.run() }
    defer { running.cancel() }
    _ = try await MoneyFixture.loaded(list.listing, "every expense") { $0.rows.total == 3 }

    list.sort = .largest
    let largest = try await MoneyFixture.loaded(list.listing, "by size") { $0.sections.first.map { if case .currency = $0.key { true } else { false } } ?? false }
    #expect(largest.sections.map(\.key) == [.currency(MoneyFixture.euro), .currency(MoneyFixture.krone)], "a krone total waiting for a rate orders them by code")
    #expect(largest.rows.items.map(\.expense.note) == ["Dinner", "Lunch", "Train"])
    #expect(ExpenseSectionCopy.title(.currency(MoneyFixture.krone), locale: MoneyFixture.english) == MoneyText.currencyName(MoneyFixture.krone, locale: MoneyFixture.english))
    let totals = [MoneyText.formatted(5_200, MoneyFixture.euro, locale: MoneyFixture.english), MoneyText.formatted(29_900, MoneyFixture.krone, locale: MoneyFixture.english)]
    #expect(ExpenseSectionCopy.summary(largest.summary, locale: MoneyFixture.english) == (["3 expenses"] + totals).joined(separator: " · "))
  }

  @Test("should read the dates back as the choice they came from and apply only a filter that reads")
  func draftsTheSheet() async throws {
    let context = try await Self.seeded()
    let options = try #require(try await MoneyReads.expenseFilterOptions(in: context.stores, today: TestClock.day0))
    let english = MoneyFixture.english

    let current = ExpenseFiltersDraft(ExpenseFilter(dates: .span(try Self.thisMonth())), options: options, today: TestClock.day0, locale: english)
    #expect(current.dateChoice == .thisMonth)
    #expect(current.dateChoices == [.any, .thisMonth, .month, .range], "no trip to pick without one")
    #expect(current.month == options.months.dropFirst().first, "a month picks last month first")

    let february = try #require(DateSpan.month(of: TestClock.day(-10)))
    #expect(ExpenseFiltersDraft(ExpenseFilter(dates: .span(february)), options: options, today: TestClock.day0, locale: english).dateChoice == .month)
    let days = try #require(DateSpan(start: TestClock.day(-5), end: TestClock.day(-1)))
    let custom = ExpenseFiltersDraft(ExpenseFilter(dates: .span(days)), options: options, today: TestClock.day0, locale: english)
    #expect(custom.dateChoice == .range && custom.from == days.start && custom.through == days.end)

    custom.through = TestClock.day(-6)
    #expect(custom.datesIssue != nil && !custom.canApply)
    custom.through = days.end
    custom.toggle(MoneyFixture.krone)
    custom.toggle(.refunded)
    custom.toggle(.refunded)
    custom.amountCurrency = MoneyFixture.krone
    custom.amountComparison = .atMost
    custom.amountText = "12.345"
    #expect(custom.amountIssue != nil && !custom.canApply, "a krone amount has two decimal places")
    custom.amountText = "1,000"
    #expect(
      custom.filter
        == ExpenseFilter(
          dates: .span(days), currencies: [MoneyFixture.krone], amount: ExpenseAmountBound(currency: MoneyFixture.krone, comparison: .atMost, minor: 100_000)))

    custom.reset()
    #expect(custom.filter == ExpenseFilter())
    let reopened = ExpenseFiltersDraft(
      ExpenseFilter(amount: ExpenseAmountBound(currency: MoneyFixture.krone, comparison: .atLeast, minor: 2_550)), options: options, today: TestClock.day0,
      locale: english)
    #expect(reopened.amountText == "25.50" && reopened.amountCurrency == MoneyFixture.krone)
  }
}

@MainActor
@Suite("Trip planning", TestTimeLimit.standard)
struct TripPlanningFormTests {
  @Test("should start a planned trip tomorrow for a week, away from the usual currency, and take the suggested limit in one tap")
  func presetsATripAndAcceptsTheHint() async throws {
    let context = try await MoneyFixture.context()
    let bergen = try await BudgetFixture.create(context, BudgetFixture.trip("Bergen", from: -3, through: -1, currency: MoneyFixture.krone, limit: 100_000))
    try await MoneyFixture.expense(context, 30_000, MoneyFixture.krone, on: TestClock.day(-2), note: "Hotel")
    try await MoneyFixture.expense(context, 500, note: "Coffee")
    try await MoneyFixture.expense(context, 700, note: "Lunch")

    let options = try await BudgetFixture.formOptions(context)
    #expect(TripPlanning.offers(options.standings), "the only trip has ended")
    let form = BudgetForm(plansTrip: true, options: options, context: context, locale: MoneyFixture.english)
    #expect(form.kind == .trip)
    #expect(form.from == TestClock.day(1) && form.through == TestClock.day(7))
    #expect(form.currency == MoneyFixture.krone, "euros are the usual currency lately, so the trip starts in kroner")
    #expect(!form.hasChanges, "a preset is no change to discard")

    let suggestion = try #require(form.offeredSuggestion)
    #expect(suggestion.trip.id == bergen)
    #expect(suggestion.dailyMinor == 10_000 && suggestion.limitMinor == 70_000)
    form.useSuggestion()
    #expect(form.limitText == "700.00")
    #expect(form.offeredSuggestion == nil, "the hint goes once its limit is typed")

    form.through = TestClock.day(3)
    #expect(form.offeredSuggestion?.limitMinor == 30_000, "the hint follows the dates")
    form.select(MoneyFixture.euro)
    #expect(form.offeredSuggestion == nil, "no earlier trip in euros")
    form.kind = .monthly
    #expect(form.suggestion == nil)
    #expect(BudgetForm(options: options, context: context, locale: MoneyFixture.english).from == TestClock.day0, "Add Budget keeps its own dates")
  }

  @Test("should say how many days are left and what a running trip spends a day")
  func readsARunningTrip() async throws {
    let context = try await MoneyFixture.context()
    let lisbon = try await BudgetFixture.create(context, BudgetFixture.trip("Lisbon", from: -1, through: 4))
    try await MoneyFixture.expense(context, 9_000, note: "Hotel")

    let row = try await BudgetFixture.row(context, lisbon)
    #expect(row.details.first == "5 days left of the trip")
    #expect(row.details.contains("€45.00 a day so far"), "€90.00 over the two days so far")
    #expect(!TripPlanning.offers(try await BudgetFixture.standings(context)))
  }
}

@MainActor
@Suite("Budget trend", TestTimeLimit.standard)
struct BudgetTrendModelTests {
  @Test("should move the Money stepper to a bar's month under Month and follow the budget picked")
  func stepsToABarsMonth() async throws {
    let context = try await MoneyFixture.context(budgetMinor: 50_000)
    try await MoneyFixture.expense(context, 800, on: TestClock.day(-10), note: "Last month")
    let model = MoneyModel(context: context)
    let running = Task { await model.run() }
    defer { running.cancel() }

    let trend = try #require(try await MoneyFixture.loaded(model.trend, "the trend") { $0 != nil })
    #expect(trend.months.count == BudgetTrend.monthCount && trend.budget.isHome)
    let content = BudgetTrendContent(trend, locale: MoneyFixture.english)
    let february = try #require(content.bars.first { $0.month == LocalDate(isoString: "2026-02-01") })
    #expect(february.label == "Feb")
    #expect(february.accessibilityLabel == "February 2026")
    #expect(february.accessibilityValue == "€8.00 of €500.00")

    model.select(.year)
    model.show(month: february.month)
    #expect(model.range == .month)
    #expect(model.anchor == LocalDate(isoString: "2026-02-28"))
    let period = try #require(try await MoneyFixture.loaded(model.period, "February") { $0?.period.start == february.month })
    #expect(period.range == .month && period.spend.spent.totalMinor == 800)
    _ = try await MoneyFixture.loaded(model.list.listing, "February's expenses") { $0.rows.total == 1 }

    model.show(month: TestClock.day0)
    #expect(model.anchor == nil, "the month holding today follows the account's day")

    let kroner = try await BudgetFixture.create(context, BudgetDraft(name: "Kroner", currency: MoneyFixture.krone, limitMinor: 40_000, period: .monthly))
    _ = try await MoneyFixture.loaded(model.trend, "the kroner budget offered") { $0?.monthlyBudgets.count == 2 }
    model.trendBudget = kroner
    let picked = try #require(try await MoneyFixture.loaded(model.trend, "the kroner trend") { $0?.budget.id == kroner })
    #expect(picked.months.count == 1, "a budget made this month has one month")
  }
}
