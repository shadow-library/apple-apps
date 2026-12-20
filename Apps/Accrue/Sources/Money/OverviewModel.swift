import AccrueCore
import Foundation
import Observation
import ShadowAppShell

/// The overview: one period's budgets and one currency's spending, browsed back from the one holding the account's day, with the subscriptions as they stand now.
@MainActor
@Observable
final class OverviewModel {
  let overview = MoneyFeed<MoneyOverview>()
  let period = MoneyFeed<MoneyPeriod>()
  let subscriptions: SubscriptionsModel
  let list: ExpenseListModel
  /// The currency the owner picked; nil for the one they use most.
  private(set) var chosenCurrency: CurrencyCode?
  private(set) var range: FinanceRange = .month
  /// The day the browsed period holds; nil for the period holding the account's day.
  private(set) var anchor: LocalDate?
  @ObservationIgnored let context: AccrueScreenContext
  @ObservationIgnored private var today: LocalDate?

  init(context: AccrueScreenContext) {
    self.context = context
    subscriptions = SubscriptionsModel(context: context)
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
    guard let value = period.state.value, value.range == range, value.period == browsedPeriod else { return nil }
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

  /// The currency the figures are for: the one picked while the period has it, else the one used most, else the first.
  func currency(in spend: RangeSpend) -> CurrencyCode? {
    [chosenCurrency, overview.state.value?.usualCurrency].compactMap(\.self).first { spend.spend(in: $0) != nil } ?? spend.currencies.first?.currency
  }

  func select(_ currency: CurrencyCode) {
    chosenCurrency = currency
  }

  /// Keeps the list of expenses to the currency shown, once there is more than one to mix.
  func show(_ currency: CurrencyCode?, in spend: RangeSpend) {
    let currencies: Set<CurrencyCode> = spend.currencies.count > 1 ? Set([currency].compactMap(\.self)) : []
    guard list.filter.currencies != currencies else { return }
    list.filter.currencies = currencies
  }

  func run() async {
    defer {
      overview.stop()
      period.stop()
      list.stop()
      today = nil
    }
    do {
      for try await today in context.observeToday() where today.date != self.today {
        self.today = today.date
        let store = context.store
        let date = today.date
        overview.follow { MoneyReads.observeOverview(in: store, today: date) }
        listPeriod()
        list.follow(today: date)
        followPeriod()
      }
    } catch {
      overview.fail(error)
      period.fail(error)
    }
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
    let store = context.store
    let range = range
    let anchor = anchor
    period.follow { MoneyReads.observePeriod(in: store, range: range, anchor: anchor, today: today) }
  }
}
