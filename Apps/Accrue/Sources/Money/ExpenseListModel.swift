import AccrueCore
import Foundation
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
  static let overviewPageSize = 5
  static let pageSize = 50
  static let searchDelay: Duration = .milliseconds(250)

  let listing = MoneyFeed<ExpenseListing>()
  let options = MoneyFeed<ExpenseFilterOptions>()
  var filter: ExpenseFilter {
    didSet { if filter != oldValue { restart() } }
  }
  var search = "" {
    didSet { if search != oldValue { restartAfterTyping() } }
  }
  var sort: ExpenseSort = .newest {
    didSet { if sort != oldValue { restart() } }
  }
  private(set) var limit: Int
  private(set) var today: LocalDate?
  @ObservationIgnored let context: AccrueScreenContext
  @ObservationIgnored private let pageSize: Int
  @ObservationIgnored private var typing: Task<Void, Never>?
  @ObservationIgnored private var runs = LatestRun()

  init(context: AccrueScreenContext, scope: ExpenseListScope = ExpenseListScope(), pageSize: Int = ExpenseListModel.pageSize) {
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
    guard let options = options.state.value, let today else { return [] }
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
    let run = runs.begin()
    stop()
    defer {
      if runs.isLatest(run) {
        stop()
        options.stop()
      }
    }
    do {
      for try await today in context.observeToday() where today.date != self.today {
        follow(today: today.date)
        let store = context.store
        let date = today.date
        options.follow { MoneyReads.observeExpenseFilterOptions(in: store, today: date) }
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

  /// Nothing is read before the account's day is known, so the overview's list never shows every expense before its period is set.
  private func restart(resettingLimit: Bool = true) {
    if resettingLimit { limit = pageSize }
    guard today != nil, let query else { return }
    let store = context.store
    listing.follow { MoneyReads.observeExpenses(in: store, matching: query) }
  }
}
