import Foundation
import MemoirCore
import Observation
import ShadowAppShell

/// Which expenses a list shows: the range's period holding `anchor`, or the account's day without one, a search on note and merchant, and a category.
nonisolated struct ExpenseListScope: Hashable, Sendable {
  var range: FinanceRange = .month
  var anchor: LocalDate?
  var search = ""
  var category: CategoryKey?
}

/// The expenses of one period, searched on note and merchant and filtered to a category, newest first and paged.
@MainActor
@Observable
final class ExpenseListModel {
  static let overviewPageSize = 8
  static let pageSize = 50
  static let searchDelay: Duration = .milliseconds(250)

  let listing = MoneyFeed<ExpenseListing>()
  var range: FinanceRange {
    didSet { if range != oldValue { restart() } }
  }
  var anchor: LocalDate? {
    didSet { if anchor != oldValue { restart() } }
  }
  var search = "" {
    didSet { if search != oldValue { restartAfterTyping() } }
  }
  var category: CategoryKey? {
    didSet { if category != oldValue { restart() } }
  }
  private(set) var limit: Int
  private(set) var today: LocalDate?
  @ObservationIgnored let context: MemoirScreenContext
  @ObservationIgnored private let pageSize: Int
  @ObservationIgnored private var typing: Task<Void, Never>?

  init(context: MemoirScreenContext, scope: ExpenseListScope = ExpenseListScope(), pageSize: Int = ExpenseListModel.pageSize) {
    self.context = context
    range = scope.range
    anchor = scope.anchor
    search = scope.search
    category = scope.category
    self.pageSize = pageSize
    limit = pageSize
  }

  var scope: ExpenseListScope { ExpenseListScope(range: range, anchor: anchor, search: search, category: category) }

  /// The period listed: the one holding the anchor, or today when the anchor is later.
  var period: DateSpan? {
    guard let today else { return nil }
    return range.period(containing: min(anchor ?? today, today))
  }

  var query: ExpenseQuery? {
    guard let span = period, let page = try? PageRequest(offset: 0, limit: limit) else { return nil }
    return ExpenseQuery(span: span, search: search, category: category, page: page)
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

  /// Follows the account's day on its own, for a screen that shows only the list.
  func run() async {
    defer { stop() }
    do {
      for try await today in context.observeToday() { follow(today: today.date) }
    } catch {
      listing.fail(error)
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

  private func restart(resettingLimit: Bool = true) {
    if resettingLimit { limit = pageSize }
    guard let query else { return }
    let stores = context.stores
    listing.follow { MoneyReads.observeExpenses(in: stores, matching: query) }
  }
}

/// The Money screen: one period's spending and budgets, browsed back from the one holding the account's day, with the subscriptions' monthly cost and
/// everything else as it stands now.
@MainActor
@Observable
final class MoneyModel {
  let overview = MoneyFeed<MoneyOverview?>()
  let period = MoneyFeed<MoneyPeriod?>()
  let subscriptions = MoneyFeed<SubscriptionsOverview?>()
  let list: ExpenseListModel
  /// The budgets rail shows every budget under way added up in the home currency instead of one by one.
  var showsConsolidated = false
  /// The Spent figure adds every currency up in the home currency too.
  var showsSpentInHome = false
  /// The currency "Where it went" breaks down; nil for the period's largest.
  var breakdownCurrency: CurrencyCode?
  @ObservationIgnored let context: MemoirScreenContext
  @ObservationIgnored private var today: LocalDate?

  init(context: MemoirScreenContext) {
    self.context = context
    list = ExpenseListModel(context: context, pageSize: ExpenseListModel.overviewPageSize)
  }

  var range: FinanceRange {
    get { list.range }
    set {
      guard newValue != list.range else { return }
      list.range = newValue
      browse(to: list.anchor)
    }
  }

  /// The day the browsed period holds; nil for the period holding the account's day.
  var anchor: LocalDate? { list.anchor }

  /// The browsed period as last read, while it is the one asked for.
  var shownPeriod: MoneyPeriod? {
    guard let value = period.state.value ?? nil, value.range == range, value.period == list.period else { return nil }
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

  /// The currency "Where it went" shows: the one picked while the period still has it, else the period's largest.
  func breakdown(of spend: RangeSpend) -> CurrencyBreakdown? {
    spend.breakdowns.first { $0.currency == breakdownCurrency } ?? spend.breakdowns.first
  }

  func run() async {
    defer {
      overview.stop()
      period.stop()
      subscriptions.stop()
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
        list.follow(today: date)
        followPeriod()
      }
    } catch {
      overview.fail(error)
      period.fail(error)
    }
  }

  func subscriptionName(_ id: UUID) -> String? {
    subscriptions.state.value??.items.first { $0.subscription.id == id }?.subscription.name
  }

  /// A day in a period that holds today is no anchor, so the period keeps following the account's day.
  private func browse(to anchor: LocalDate?) {
    let holdsToday = anchor.map { day in today.map { range.period(containing: day)?.contains($0) == true } ?? false } ?? true
    list.anchor = holdsToday ? nil : anchor
    followPeriod()
  }

  private func followPeriod() {
    guard let today else { return }
    let stores = context.stores
    let range = range
    let anchor = anchor
    period.follow { MoneyReads.observePeriod(in: stores, range: range, anchor: anchor, today: today) }
  }
}
