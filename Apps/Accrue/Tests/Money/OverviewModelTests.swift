import AccrueCore
import Foundation
import ShadowAppShell
import ShadowStore
import Testing

@testable import Accrue

@MainActor
@Suite("OverviewModel", TestTimeLimit.standard)
struct OverviewModelTests {
  @Test("should load the period and emit again when an expense is written")
  func loadsAndReemits() async throws {
    let context = try await MoneyFixture.context(limitMinor: 50_000)
    let model = OverviewModel(context: context)
    let running = Task { await model.run() }
    defer { running.cancel() }

    let empty = try await MoneyFixture.loaded(model.period, "the empty month")
    #expect(empty.spend.currencies.map(\.totalMinor) == [0, 0], "every budgeted currency shows, spent in or not")
    #expect(empty.standings?.standing(of: MoneyFixture.main)?.leftMinor == 50_000)

    try await MoneyFixture.expense(context, 1840, note: "Lunch")
    let spent = try await MoneyFixture.loaded(model.period, "the month with the lunch") { $0.spend.spend(in: MoneyFixture.euro)?.totalMinor == 1840 }
    #expect(spent.standings?.standing(of: MoneyFixture.main)?.leftMinor == 48_160)
    #expect(spent.spend.spend(in: MoneyFixture.euro)?.daysLogged == 1)
    let listing = try await MoneyFixture.loaded(model.list.listing, "the list with the lunch") { $0.rows.total == 1 }
    #expect(listing.rows.items.map(\.expense.note) == ["Lunch"])
  }

  @Test("should read the list again when the screen comes back on the same day")
  func restartsTheListOnReturn() async throws {
    let context = try await MoneyFixture.context()
    try await MoneyFixture.expense(context, 1200, note: "Before")
    let model = OverviewModel(context: context)
    let first = Task { await model.run() }
    _ = try await MoneyFixture.loaded(model.list.listing, "the first listing") { $0.rows.total == 1 }
    first.cancel()
    await first.value

    try await MoneyFixture.expense(context, 800, note: "While away")
    let second = Task { await model.run() }
    defer { second.cancel() }
    let listing = try await MoneyFixture.loaded(model.list.listing, "the listing after coming back") { $0.rows.total == 2 }
    #expect(Set(listing.rows.items.compactMap(\.expense.note)) == ["Before", "While away"])
  }

  @Test("should read the full list again when it comes back on the same day")
  func restartsTheFullListOnReturn() async throws {
    let context = try await MoneyFixture.context()
    try await MoneyFixture.expense(context, 1200, note: "Before")
    let list = ExpenseListModel(context: context)
    let first = Task { await list.run() }
    _ = try await MoneyFixture.loaded(list.listing, "the first listing") { $0.rows.total == 1 }
    first.cancel()
    await first.value

    try await MoneyFixture.expense(context, 800, note: "While away")
    let second = Task { await list.run() }
    defer { second.cancel() }
    let listing = try await MoneyFixture.loaded(list.listing, "the listing after coming back") { $0.rows.total == 2 }
    #expect(Set(listing.rows.items.compactMap(\.expense.note)) == ["Before", "While away"])
  }

  @Test("should show no currency and offer none for a new expense without a budget")
  func showsNothingWithoutABudget() async throws {
    let context = try await MoneyFixture.context(budgets: [])
    let model = OverviewModel(context: context)
    let running = Task { await model.run() }
    defer { running.cancel() }

    let overview = try await MoneyFixture.loaded(model.overview, "the overview")
    #expect(overview.usualCurrency == nil && overview.subscriptions.isEmpty)
    let month = try await MoneyFixture.loaded(model.period, "the month")
    #expect(month.spend.currencies.isEmpty && month.standings?.budgets.isEmpty == true)
    #expect(model.currency(in: month.spend) == nil)
    let options = try await MoneyFixture.options(context)
    #expect(options.defaultCurrency(on: TestClock.day0) == nil)
    #expect(options.currencies(on: TestClock.day0, including: nil).isEmpty && options.monthlyCurrencies(including: nil).isEmpty)
  }

  @Test("should offer the currencies with a budget on the date, and keep a saved expense's own")
  func offersBudgetedCurrencies() async throws {
    let context = try await MoneyFixture.context()
    _ = try await BudgetFixture.create(context, BudgetFixture.trip("Tokyo", from: 2, through: 4, currency: MoneyFixture.yen))
    let options = try await MoneyFixture.options(context)

    #expect(Set(options.currencies(on: TestClock.day0, including: nil)) == [MoneyFixture.euro, MoneyFixture.krone])
    #expect(options.currencies(on: TestClock.day(3), including: nil).last == MoneyFixture.yen, "the trip covers the date")
    let kept = options.currencies(on: TestClock.day0, including: MoneyFixture.dinar)
    #expect(kept.first == MoneyFixture.dinar && Set(kept) == [MoneyFixture.dinar, MoneyFixture.euro, MoneyFixture.krone])
  }

  @Test("should page, search and filter the list, and restart it when the range changes")
  func pagesSearchesAndFilters() async throws {
    let context = try await MoneyFixture.context()
    for index in 0..<10 {
      try await MoneyFixture.expense(
        context, Int64(100 + index), category: index < 3 ? MoneyFixture.transport : MoneyFixture.food, note: index == 4 ? "Coffee beans" : "Item \(index)")
    }
    try await MoneyFixture.expense(context, 999, on: TestClock.day(-10), note: "Last month")
    let model = OverviewModel(context: context)
    let running = Task { await model.run() }
    defer { running.cancel() }

    let first = try await MoneyFixture.loaded(model.list.listing, "the first page") { $0.rows.total == 10 }
    #expect(first.rows.items.count == ExpenseListModel.overviewPageSize)
    #expect(first.rows.hasMore)

    model.list.showMore()
    let all = try await MoneyFixture.loaded(model.list.listing, "the second page") { $0.rows.items.count == 10 }
    #expect(!all.rows.hasMore)

    model.list.search = "COFFEE"
    let searched = try await MoneyFixture.loaded(model.list.listing, "the search") { $0.rows.total == 1 }
    #expect(searched.rows.items.first?.expense.note == "Coffee beans")
    #expect(model.list.limit == ExpenseListModel.overviewPageSize, "a new search starts from the first page")
    let scope = ExpenseListScope(filter: ExpenseFilter(dates: .span(try #require(DateSpan.month(of: TestClock.day0)))), search: "COFFEE")
    #expect(model.list.scope == scope)
    let shown = ExpenseListModel(context: context, scope: scope)
    let running2 = Task { await shown.run() }
    defer { running2.cancel() }
    let all2 = try await MoneyFixture.loaded(shown.listing, "the full list of the same scope") { $0.rows.total == 1 }
    #expect(all2.rows.items.first?.expense.note == "Coffee beans")

    model.list.search = ""
    model.list.filter.categories = [MoneyFixture.transport]
    let filtered = try await MoneyFixture.loaded(model.list.listing, "the category") { $0.rows.total == 3 }
    #expect(filtered.rows.items.allSatisfy { $0.expense.category == MoneyFixture.transport })

    model.list.filter.categories = []
    model.select(.year)
    _ = try await MoneyFixture.loaded(model.list.listing, "the year") { $0.rows.total == 11 }
    model.select(.week)
    _ = try await MoneyFixture.loaded(model.list.listing, "the week") { $0.rows.total == 10 }
  }

  @Test("should step back to the earliest expense's period and forward to today's, taking the list along and keeping the day across ranges")
  func browsesPeriods() async throws {
    let context = try await MoneyFixture.context()
    try await MoneyFixture.expense(context, 1200, note: "This month")
    try await MoneyFixture.expense(context, 800, on: TestClock.day(-10), note: "Last month")
    let model = OverviewModel(context: context)
    let running = Task { await model.run() }
    defer { running.cancel() }
    let february = try #require(LocalDate(isoString: "2026-02-01"))

    _ = try await MoneyFixture.loaded(model.period, "this month") { $0.isCurrent == true }
    #expect(model.anchor == nil)
    #expect(model.canStepBack && !model.canStepForward, "forward stops at the month holding today")

    model.stepBack()
    let last = try await MoneyFixture.loaded(model.period, "February") { $0.period.start == february }
    #expect(model.anchor == LocalDate(isoString: "2026-02-28"))
    #expect(!model.canStepBack, "back stops at the month holding the earliest expense")
    #expect(model.canStepForward)
    #expect(last.spend.currencies.map(\.totalMinor) == [800, 0])
    #expect(!last.isCurrent)
    let listing = try await MoneyFixture.loaded(model.list.listing, "February's expenses") { $0.rows.total == 1 }
    #expect(listing.rows.items.map(\.expense.note) == ["Last month"])
    #expect(model.list.scope.filter.dates == .span(try #require(DateSpan.month(of: february))), "See All opens the same period")

    model.select(.week)
    _ = try await MoneyFixture.loaded(model.period, "the week holding February 28") { $0.period.start == LocalDate(isoString: "2026-02-23") }
    #expect(model.anchor == LocalDate(isoString: "2026-02-28"), "the day browsed to is kept across ranges")

    model.select(.year)
    _ = try await MoneyFixture.loaded(model.period, "this year") { $0.range == .year && $0.isCurrent == true }
    #expect(model.anchor == nil, "a period holding today follows the account's day")

    model.select(.month)
    _ = try await MoneyFixture.loaded(model.period, "this month again") { $0.range == .month && $0.isCurrent == true }
    model.stepBack()
    _ = try await MoneyFixture.loaded(model.period, "February again") { $0.period.start == february }
    model.stepForward()
    _ = try await MoneyFixture.loaded(model.period, "back to this month") { $0.isCurrent == true }
    #expect(model.anchor == nil)
    #expect(try await MoneyFixture.loaded(model.list.listing, "this month's expenses") { $0.rows.total == 1 }.rows.items.first?.expense.note == "This month")
  }

  @Test("should start on the currency used most, show the one picked while the period has it, and total each apart")
  func focusesOnOneCurrency() async throws {
    let context = try await MoneyFixture.context()
    try await MoneyFixture.expense(context, 1000)
    try await MoneyFixture.expense(context, 29_900, MoneyFixture.krone, category: MoneyFixture.transport, note: "Train")
    try await MoneyFixture.expense(context, 5_000, MoneyFixture.krone, note: "Lunch")
    let model = OverviewModel(context: context)
    let running = Task { await model.run() }
    defer { running.cancel() }

    let overview = try await MoneyFixture.loaded(model.overview, "the currency used most") { $0.usualCurrency == MoneyFixture.krone }
    #expect(overview.usualCurrency == MoneyFixture.krone)
    let spend = try await MoneyFixture.loaded(model.period, "all three expenses") { $0.spend.currencies.map(\.count).reduce(0, +) == 3 }.spend
    #expect(spend.spend(in: MoneyFixture.euro)?.totalMinor == 1000)
    #expect(spend.spend(in: MoneyFixture.krone)?.categories.map(\.totalMinor) == [29_900, 5_000])
    #expect(model.chosenCurrency == nil && model.currency(in: spend) == MoneyFixture.krone)

    model.select(MoneyFixture.euro)
    #expect(model.currency(in: spend) == MoneyFixture.euro)
    model.select(MoneyFixture.yen)
    #expect(model.currency(in: spend) == MoneyFixture.krone, "a currency the period has none of falls back to the one used most")
  }

  @Test("should keep the list to the currency shown while there is more than one, and to none with a single budget")
  func filtersTheListByCurrency() async throws {
    let context = try await MoneyFixture.context()
    try await MoneyFixture.expense(context, 1000, note: "Lunch")
    try await MoneyFixture.expense(context, 29_900, MoneyFixture.krone, note: "Train")
    let model = OverviewModel(context: context)
    let running = Task { await model.run() }
    defer { running.cancel() }
    let spend = try await MoneyFixture.loaded(model.period, "both expenses") { $0.spend.currencies.map(\.count).reduce(0, +) == 2 }.spend

    model.show(MoneyFixture.krone, in: spend)
    let kroner = try await MoneyFixture.loaded(model.list.listing, "the kroner") { $0.rows.total == 1 }
    #expect(kroner.rows.items.map(\.expense.note) == ["Train"])
    #expect(model.list.scope.filter.currencies == [MoneyFixture.krone], "See All opens the same currency")
    model.show(MoneyFixture.euro, in: spend)
    _ = try await MoneyFixture.loaded(model.list.listing, "the euros") { $0.rows.items.map(\.expense.note) == ["Lunch"] }

    let single = OverviewModel(context: try await MoneyFixture.context(budgets: [MoneyFixture.euro]))
    let following = Task { await single.run() }
    defer { following.cancel() }
    let alone = try await MoneyFixture.loaded(single.period, "the one budget").spend
    single.show(single.currency(in: alone), in: alone)
    #expect(single.list.filter.currencies.isEmpty)
  }

  @Test("should name the next subscription in the note and count and total only the shown currency's")
  func describesSubscriptions() async throws {
    let context = try await MoneyFixture.context()
    let options = try await MoneyFixture.options(context)
    for (name, amount, currency, day) in [("Music", "11.99", MoneyFixture.euro, 3), ("Cloud", "99", MoneyFixture.krone, 9)] {
      let form = SubscriptionForm(options: options, context: context, locale: MoneyFixture.english)
      form.name = name
      form.amountText = amount
      form.currency = currency
      form.nextDue = TestClock.day(day)
      #expect(await form.save() != nil)
    }
    let model = OverviewModel(context: context)
    let running = [Task { await model.run() }, Task { await model.subscriptions.run() }]
    defer { for task in running { task.cancel() } }

    let overview = try await MoneyFixture.loaded(model.overview, "the overview") { $0.subscriptions.map(\.activeCount).reduce(0, +) == 2 }
    _ = try await MoneyFixture.loaded(model.subscriptions.overview, "the subscriptions") { $0.items.count == 2 }
    #expect(overview.subscriptions(in: MoneyFixture.euro).monthlyMinor == 1199)
    #expect(overview.subscriptions(in: MoneyFixture.krone).monthlyMinor == 9900)
    #expect(overview.subscriptions(in: MoneyFixture.yen).activeCount == 0)
    let note = MoneyNotes.subscriptions(overview, in: MoneyFixture.euro, name: model.subscriptions.name, locale: MoneyFixture.english)
    #expect(note.hasPrefix("1 active") && note.contains("Music"))
  }
}
