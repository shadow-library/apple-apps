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
    let context = try await MoneyFixture.context(budgetMinor: 50_000)
    let model = OverviewModel(context: context)
    let running = Task { await model.run() }
    defer { running.cancel() }

    let empty = try await MoneyFixture.loaded(model.period, "the empty month") { $0 != nil }
    #expect(empty?.spend.spent.totalMinor == 0)
    #expect(empty?.standings?.homeBudget?.leftMinor == 50_000)

    try await MoneyFixture.expense(context, 1840, note: "Lunch")
    let spent = try await MoneyFixture.loaded(model.period, "the month with the lunch") { $0?.spend.spent.totalMinor == 1840 }
    #expect(spent?.standings?.homeBudget?.leftMinor == 48_160)
    #expect(spent?.spend.daysLogged == 1)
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

  @Test("should show nothing to total before the vault has a home currency")
  func waitsForABaseCurrency() async throws {
    let context = try await MoneyFixture.context(home: nil)
    let model = OverviewModel(context: context)
    let running = Task { await model.run() }
    defer { running.cancel() }

    try await TestClock.until("the overview") { model.overview.state.value != nil }
    #expect(model.overview.state == .loaded(nil))
    let options = try await MoneyFixture.options(context)
    #expect(options.home == nil)
    #expect(options.currencies(including: nil).first == MoneyFixture.euro, "the list still offers its currencies")
  }

  @Test("should offer only the home currency and the enabled ones, and keep a saved expense's own")
  func offersOnlyEnabledCurrencies() async throws {
    let options = try await MoneyFixture.options(try await MoneyFixture.context(home: MoneyFixture.euro, enabled: [MoneyFixture.euro, MoneyFixture.krone]))

    #expect(options.currencies(including: nil) == [MoneyFixture.euro, MoneyFixture.krone])
    #expect(options.currencies(including: MoneyFixture.yen) == [MoneyFixture.yen, MoneyFixture.euro, MoneyFixture.krone])
  }

  @Test("should leave an expense waiting for a rate out of the totals, count it, and show its rate as pending")
  func leavesRatePendingExpensesOut() async throws {
    let context = try await MoneyFixture.context()
    try await MoneyFixture.expense(context, 1000)
    try await MoneyFixture.expense(context, 29_900, MoneyFixture.krone, note: "Train")
    let model = OverviewModel(context: context)
    let running = Task { await model.run() }
    defer { running.cancel() }

    let month = try #require(try await MoneyFixture.loaded(model.period, "the month") { $0 != nil })
    #expect(month.spend.spent.totalMinor == 1000)
    #expect(month.spend.spent.pending.awaitingRate == 1)
    #expect(month.spend.spent.pending.currencies == [MoneyFixture.krone])
    let note = try #require(MoneyNotes.pending(month.spend.spent.pending))
    #expect(note.contains("1"))
    #expect(MoneyNotes.pending(.none) == nil)
    #expect(month.standings?.homeBudget?.limitMinor == nil)
    #expect(month.spend.categories.first { $0.category == MoneyFixture.food }?.pending.awaitingRate == 1)
    #expect(MoneyNotes.leftOut(month.spend.spent.pending) == [String(localized: "\(1) rate pending", table: "Money")])

    let listing = try await MoneyFixture.loaded(model.list.listing, "both rows") { $0.rows.total == 2 }
    let train = try #require(listing.rows.items.first { $0.expense.note == "Train" })
    let content = ExpenseRowContent(train, categoryName: { MoneyLabels.categoryName($0) }, locale: MoneyFixture.english)
    #expect(content.isRatePending)
    #expect(content.secondary == String(localized: "Rate pending", table: "Money"))
    #expect(content.amount == MoneyText.formatted(29_900, MoneyFixture.krone, locale: MoneyFixture.english))

    let rate = FxRateRecord(base: MoneyFixture.krone, quote: MoneyFixture.euro, date: TestClock.day0, rate: try #require(DecimalText("0.1")))
    try await context.writer.write { _, transaction in _ = try rate.create(in: &transaction) }
    let converted = try await MoneyFixture.loaded(model.period, "the month with the rate") { $0?.spend.spent.totalMinor == 3990 }
    #expect(converted?.spend.spent.pending == PendingConversions.none)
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

    _ = try await MoneyFixture.loaded(model.period, "this month") { $0?.isCurrent == true }
    #expect(model.anchor == nil)
    #expect(model.canStepBack && !model.canStepForward, "forward stops at the month holding today")

    model.stepBack()
    let last = try #require(try await MoneyFixture.loaded(model.period, "February") { $0?.period.start == february })
    #expect(model.anchor == LocalDate(isoString: "2026-02-28"))
    #expect(!model.canStepBack, "back stops at the month holding the earliest expense")
    #expect(model.canStepForward)
    #expect(last.spend.currencies.map(\.totalMinor) == [800])
    #expect(!last.isCurrent)
    let listing = try await MoneyFixture.loaded(model.list.listing, "February's expenses") { $0.rows.total == 1 }
    #expect(listing.rows.items.map(\.expense.note) == ["Last month"])
    #expect(model.list.scope.filter.dates == .span(try #require(DateSpan.month(of: february))), "See All opens the same period")

    model.select(.week)
    _ = try await MoneyFixture.loaded(model.period, "the week holding February 28") { $0?.period.start == LocalDate(isoString: "2026-02-23") }
    #expect(model.anchor == LocalDate(isoString: "2026-02-28"), "the day browsed to is kept across ranges")

    model.select(.year)
    _ = try await MoneyFixture.loaded(model.period, "this year") { $0?.range == .year && $0?.isCurrent == true }
    #expect(model.anchor == nil, "a period holding today follows the account's day")

    model.select(.month)
    _ = try await MoneyFixture.loaded(model.period, "this month again") { $0?.range == .month && $0?.isCurrent == true }
    model.stepBack()
    _ = try await MoneyFixture.loaded(model.period, "February again") { $0?.period.start == february }
    model.stepForward()
    _ = try await MoneyFixture.loaded(model.period, "back to this month") { $0?.isCurrent == true }
    #expect(model.anchor == nil)
    #expect(try await MoneyFixture.loaded(model.list.listing, "this month's expenses") { $0.rows.total == 1 }.rows.items.first?.expense.note == "This month")
  }

  @Test("should total each currency as spent and break the one picked down by category")
  func totalsEachCurrency() async throws {
    let context = try await MoneyFixture.context()
    try await MoneyFixture.expense(context, 1000)
    try await MoneyFixture.expense(context, 29_900, MoneyFixture.krone, category: MoneyFixture.transport, note: "Train")
    let model = OverviewModel(context: context)
    let running = Task { await model.run() }
    defer { running.cancel() }

    let period = try #require(try await MoneyFixture.loaded(model.period, "both currencies") { $0?.spend.currencies.count == 2 })
    let totals = SpentTotal.all(period.spend, home: period.home)
    #expect(totals.map(\.currency) == [MoneyFixture.euro, MoneyFixture.krone], "a krone total waiting for a rate orders them by code")
    #expect(
      totals.map { $0.text(locale: MoneyFixture.english) }
        == [MoneyText.formatted(1000, MoneyFixture.euro, locale: MoneyFixture.english), MoneyText.formatted(29_900, MoneyFixture.krone, locale: MoneyFixture.english)])
    #expect(model.breakdown(of: period.spend)?.currency == MoneyFixture.euro)
    model.breakdownCurrency = MoneyFixture.krone
    #expect(model.breakdown(of: period.spend)?.categories.map(\.totalMinor) == [29_900])
    model.breakdownCurrency = MoneyFixture.yen
    #expect(model.breakdown(of: period.spend)?.currency == MoneyFixture.euro, "a currency the period has none of falls back to the first")
  }

  @Test("should name the next subscription in the subscriptions note and count unconverted ones")
  func describesSubscriptions() async throws {
    let context = try await MoneyFixture.context()
    let options = try await MoneyFixture.options(context)
    let form = SubscriptionForm(options: options, context: context, locale: MoneyFixture.english)
    form.name = "Music"
    form.amountText = "11.99"
    form.nextDue = TestClock.day(3)
    #expect(await form.save() != nil)
    let model = OverviewModel(context: context)
    let running = [Task { await model.run() }, Task { await model.subscriptions.run() }]
    defer { for task in running { task.cancel() } }

    let overview = try #require(try await MoneyFixture.loaded(model.overview, "the overview") { $0?.subscriptions.activeCount == 1 })
    _ = try await MoneyFixture.loaded(model.subscriptions.overview, "the subscriptions") { $0?.items.count == 1 }
    let note = MoneyNotes.subscriptions(overview, name: model.subscriptions.name, locale: MoneyFixture.english)
    #expect(note.contains("Music"))
    #expect(overview.subscriptions.monthlyMinor == 1199)

    let cloud = SubscriptionForm(options: options, context: context, locale: MoneyFixture.english)
    cloud.name = "Cloud"
    cloud.amountText = "99"
    cloud.currency = MoneyFixture.krone
    #expect(await cloud.save() != nil)
    let unconverted = try #require(try await MoneyFixture.loaded(model.overview, "the krone subscription") { $0?.subscriptions.pending.count == 1 })
    #expect(unconverted.subscriptions.monthlyMinor == 1199, "the krone subscription has no rate and adds nothing")
    #expect(MoneyNotes.subscriptions(unconverted, name: model.subscriptions.name, locale: MoneyFixture.english).contains("NOK"))
  }
}
