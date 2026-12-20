import AccrueCore
import Foundation
import ShadowStore

/// What the expense and subscription forms offer, read once when a form opens: the categories, and the live budgets, which decide the currencies to
/// pick from, with each subscription's override, which the budget chip assigns from, savings, which an expense may draw on, and the budget periods
/// that have settled, which a saved expense never moves into.
nonisolated struct MoneyOptions: Sendable, Equatable {
  let categories: [CategoryEntry]
  let today: LocalDate
  /// The day it is where this device is now, which a new expense is dated by default, since it is logged where it was spent.
  let deviceToday: LocalDate
  let budgets: Budgets
  /// Each subscription's budget override, deleted subscriptions included, since their cycle expenses keep counting where it says.
  let subscriptionBudgets: [UUID: UUID]
  let savings: SavingsDrawOptions
  let closedPeriods: Set<PeriodCloseKey>
  /// What every refunded expense was refunded in all, as `MoneyBook` totals it.
  let refundedMinor: [UUID: Int64]
  let expenseDefaults: ExpenseDefaults

  static func load(_ context: AccrueScreenContext) async throws -> MoneyOptions {
    let today = try await context.today().date
    let now = context.clock.now()
    let deviceToday = MoneyDates.localDate(millis: AccrueClock.millis(now), in: context.clock.deviceZone()) ?? today
    let (book, budgets, subscriptions, savings, closed) = try await context.store.read { transaction in
      (
        try MoneyBook.load(from: transaction), try Budgets.live(in: transaction), try SubscriptionRecord.listing(in: transaction).entries.map(\.record),
        try SavingsDrawOptions.load(in: transaction, today: today), Set(try BudgetBook.load(from: transaction).closes.keys)
      )
    }
    let categories = try CategoriesOverview.make(book, budgets: budgets, today: today).categories
    var overrides = [UUID: UUID]()
    for subscription in subscriptions { overrides[subscription.id] = subscription.budget }
    return MoneyOptions(
      categories: categories, today: today, deviceToday: deviceToday, budgets: budgets, subscriptionBudgets: overrides, savings: savings, closedPeriods: closed,
      refundedMinor: book.refundedMinor, expenseDefaults: ExpenseDefaults(budgets: budgets, expenses: book.expenses))
  }

  static func budgets(in store: VaultStore) async throws -> Budgets {
    try await store.read { transaction in try Budgets.live(in: transaction) }
  }

  /// The currencies a budget counts on `date`, with `current` first when an expense already holds another.
  func currencies(on date: LocalDate, including current: CurrencyCode?) -> [CurrencyCode] {
    Self.including(current, in: budgets.currencies(on: date))
  }

  /// The monthly budgets' currencies, which are what a subscription or a goal can be in.
  func monthlyCurrencies(including current: CurrencyCode?) -> [CurrencyCode] {
    Self.including(current, in: budgets.currencies)
  }

  private static func including(_ current: CurrencyCode?, in offered: [CurrencyCode]) -> [CurrencyCode] {
    guard let current, !offered.contains(current) else { return offered }
    return [current] + offered
  }

  /// The currency a new expense dated `date` starts in; nil when no budget covers the date.
  func defaultCurrency(on date: LocalDate) -> CurrencyCode? {
    expenseDefaults.currency(on: date)
  }

  /// The currency a new subscription or preset starts in.
  var defaultMonthlyCurrency: CurrencyCode {
    expenseDefaults.monthlyCurrency(on: today) ?? SettingsCurrencies.supported[0]
  }

  func categories(including selected: CategoryKey?) -> [CategoryEntry] {
    categories.filter { !$0.isArchived || $0.key == selected }
  }

  func name(of key: CategoryKey) -> String {
    MoneyLabels.categoryName(key, label: categories.first { $0.key == key }?.label)
  }
}
