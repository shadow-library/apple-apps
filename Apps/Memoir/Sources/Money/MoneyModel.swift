import Foundation
import MemoirCore
import Observation
import ShadowAppShell

/// Which expenses a list opens on: a filter and a search on note and merchant.
nonisolated struct ExpenseListScope: Hashable, Sendable {
  var filter = ExpenseFilter()
  var search = ""
}

/// The expenses a filter and a search admit, in the order picked and paged; the full list also follows what its filters can offer. Filters live only as
/// long as the list.
@MainActor
@Observable
final class ExpenseListModel {
  static let overviewPageSize = 8
  static let pageSize = 50
  static let searchDelay: Duration = .milliseconds(250)

  let listing = MoneyFeed<ExpenseListing>()
  let options = MoneyFeed<ExpenseFilterOptions?>()
  var filter: ExpenseFilter {
    didSet { if filter != oldValue { restart() } }
  }
  var search = "" {
    didSet { if search != oldValue { restartAfterTyping() } }
  }
  var sort: ExpenseSort = .newest {
    didSet { if sort != oldValue { restart() } }
  }
  /// The summary adds the currencies up in the home currency too.
  var showsHomeTotal = false
  private(set) var limit: Int
  private(set) var today: LocalDate?
  @ObservationIgnored let context: MemoirScreenContext
  @ObservationIgnored private let pageSize: Int
  @ObservationIgnored private var typing: Task<Void, Never>?

  init(context: MemoirScreenContext, scope: ExpenseListScope = ExpenseListScope(), pageSize: Int = ExpenseListModel.pageSize) {
    self.context = context
    filter = scope.filter
    search = scope.search
    self.pageSize = pageSize
    limit = pageSize
  }

  var scope: ExpenseListScope { ExpenseListScope(filter: filter, search: search) }

  var query: ExpenseQuery? {
    guard let page = try? PageRequest(offset: 0, limit: limit) else { return nil }
    return ExpenseQuery(filter: filter, search: search, sort: sort, page: page)
  }

  /// The filters as removable chips, in the order the Filters sheet lists them.
  func chips(locale: Locale) -> [ExpenseFilterChip] {
    guard let options = options.state.value ?? nil, let today else { return [] }
    return ExpenseFilterChip.chips(filter, options: options, today: today, locale: locale)
  }

  func remove(_ chip: ExpenseFilterChip.Key) {
    switch chip {
    case .dates: filter.dates = .any
    case .currency(let code): filter.currencies.remove(code)
    case .budget(let id): filter.budgets.remove(id)
    case .category(let key): filter.categories.remove(key)
    case .amount: filter.amount = nil
    case .kind(let kind): filter.kinds.remove(kind)
    }
  }

  /// Keeps the dates, which say what the list is of, and clears everything else.
  func clearFilters() {
    filter = ExpenseFilter(dates: filter.dates)
  }

  func showMore() {
    limit += pageSize
    restart(resettingLimit: false)
  }

  func follow(today: LocalDate) {
    guard today != self.today else { return }
    self.today = today
    restart(resettingLimit: false)
  }

  /// Follows the account's day on its own, for the full list, with what its filters can offer.
  func run() async {
    defer {
      stop()
      options.stop()
    }
    do {
      for try await today in context.observeToday() where today.date != self.today {
        follow(today: today.date)
        let stores = context.stores
        let date = today.date
        options.follow { MoneyReads.observeExpenseFilterOptions(in: stores, today: date) }
      }
    } catch {
      listing.fail(error)
      options.fail(error)
    }
  }

  func stop() {
    typing?.cancel()
    // follow(today:) ignores the same day, so a returning screen would never read again.
    today = nil
    listing.stop()
  }

  /// Waits for a pause in typing before reading again.
  private func restartAfterTyping() {
    typing?.cancel()
    typing = Task { [weak self] in
      try? await Task.sleep(for: Self.searchDelay)
      guard !Task.isCancelled else { return }
      self?.restart()
    }
  }

  /// Nothing is read before the account's day is known, so the Money screen's list never shows every expense before its period is set.
  private func restart(resettingLimit: Bool = true) {
    if resettingLimit { limit = pageSize }
    guard today != nil, let query else { return }
    let stores = context.stores
    listing.follow { MoneyReads.observeExpenses(in: stores, matching: query) }
  }
}

/// The Money screen: one period's spending and budgets, browsed back from the one holding the account's day, with the subscriptions' monthly cost, a
/// monthly budget's last twelve months and everything else as it stands now.
@MainActor
@Observable
final class MoneyModel {
  let overview = MoneyFeed<MoneyOverview?>()
  let period = MoneyFeed<MoneyPeriod?>()
  let subscriptions = MoneyFeed<SubscriptionsOverview?>()
  let trend = MoneyFeed<BudgetTrend?>()
  let list: ExpenseListModel
  /// The budgets rail shows every budget under way added up in the home currency instead of one by one.
  var showsConsolidated = false
  /// The Spent figure adds every currency up in the home currency too.
  var showsSpentInHome = false
  /// The currency "Where it went" breaks down; nil for the period's largest.
  var breakdownCurrency: CurrencyCode?
  /// The monthly budget the trend shows; nil for Home.
  var trendBudget: UUID? {
    didSet { if trendBudget != oldValue { followTrend() } }
  }
  private(set) var range: FinanceRange = .month
  /// The day the browsed period holds; nil for the period holding the account's day.
  private(set) var anchor: LocalDate?
  @ObservationIgnored let context: MemoirScreenContext
  @ObservationIgnored private var today: LocalDate?

  init(context: MemoirScreenContext) {
    self.context = context
    list = ExpenseListModel(context: context, pageSize: ExpenseListModel.overviewPageSize)
  }

  /// The browsed period: the one holding the anchor, or today when the anchor is later.
  var browsedPeriod: DateSpan? {
    guard let today else { return nil }
    return range.period(containing: min(anchor ?? today, today))
  }

  func select(_ range: FinanceRange) {
    guard range != self.range else { return }
    self.range = range
    browse(to: anchor)
  }

  /// The browsed period as last read, while it is the one asked for.
  var shownPeriod: MoneyPeriod? {
    guard let value = period.state.value ?? nil, value.range == range, value.period == browsedPeriod else { return nil }
    return value
  }

  var canStepBack: Bool { shownPeriod?.previousAnchor != nil }
  var canStepForward: Bool { shownPeriod?.nextAnchor != nil }

  func stepBack() {
    guard let previous = shownPeriod?.previousAnchor else { return }
    browse(to: previous)
  }

  func stepForward() {
    guard let next = shownPeriod?.nextAnchor else { return }
    browse(to: next)
  }

  /// Browses to the month holding `day`, a bar of the trend, under Month.
  func show(month day: LocalDate) {
    range = .month
    browse(to: DateSpan.month(of: day)?.end ?? day)
  }

  /// The currency "Where it went" shows: the one picked while the period still has it, else the period's largest.
  func breakdown(of spend: RangeSpend) -> CurrencyBreakdown? {
    spend.breakdowns.first { $0.currency == breakdownCurrency } ?? spend.breakdowns.first
  }

  func run() async {
    defer {
      overview.stop()
      period.stop()
      subscriptions.stop()
      trend.stop()
      list.stop()
      today = nil
    }
    do {
      for try await today in context.observeToday() where today.date != self.today {
        self.today = today.date
        let stores = context.stores
        let date = today.date
        overview.follow { MoneyReads.observeOverview(in: stores, today: date) }
        subscriptions.follow { MoneyReads.observeSubscriptions(in: stores, today: date) }
        listPeriod()
        list.follow(today: date)
        followPeriod()
        followTrend()
      }
    } catch {
      overview.fail(error)
      period.fail(error)
      trend.fail(error)
    }
  }

  func subscriptionName(_ id: UUID) -> String? {
    subscriptions.state.value??.items.first { $0.subscription.id == id }?.subscription.name
  }

  /// A day in a period that holds today is no anchor, so the period keeps following the account's day.
  private func browse(to anchor: LocalDate?) {
    let holdsToday = anchor.map { day in today.map { range.period(containing: day)?.contains($0) == true } ?? false } ?? true
    self.anchor = holdsToday ? nil : anchor
    listPeriod()
    followPeriod()
  }

  private func listPeriod() {
    guard let span = browsedPeriod else { return }
    list.filter.dates = .span(span)
  }

  private func followPeriod() {
    guard let today else { return }
    let stores = context.stores
    let range = range
    let anchor = anchor
    period.follow { MoneyReads.observePeriod(in: stores, range: range, anchor: anchor, today: today) }
  }

  private func followTrend() {
    guard let today else { return }
    let stores = context.stores
    let budget = trendBudget
    trend.follow { MoneyReads.observeTrend(of: budget, in: stores, today: today) }
  }
}
