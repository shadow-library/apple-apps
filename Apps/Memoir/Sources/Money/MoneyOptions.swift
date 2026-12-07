import Foundation
import MemoirCore
import ShadowStore

/// What the expense and subscription forms offer, read once when a form opens: the home currency, the currencies to pick from, the categories, and the
/// live budgets with each subscription's override, which the budget chip assigns from, savings, which an expense may draw on, and the budget periods
/// that have settled, which a saved expense never moves into.
nonisolated struct MoneyOptions: Sendable, Equatable {
  let home: CurrencyCode?
  let enabled: [CurrencyCode]
  let categories: [CategoryEntry]
  let today: LocalDate
  /// The day it is where this device is now, which a new expense is dated by default, since it is logged where it was spent.
  let deviceToday: LocalDate
  let budgets: Budgets
  /// Each subscription's budget override, deleted subscriptions included, since their cycle expenses keep counting where it says.
  let subscriptionBudgets: [UUID: UUID]
  /// Nil before the vault has settings.
  let savings: SavingsDrawOptions?
  let settledPeriods: Set<MoneyCloseKey>
  /// What every refunded expense was refunded in all, as `MoneyBook` totals it.
  let refundedMinor: [UUID: Int64]
  /// Nil before the vault has settings.
  let expenseDefaults: ExpenseDefaults?

  static func load(_ context: MemoirScreenContext) async throws -> MoneyOptions {
    let today = try await context.today().date
    let now = context.clock.now()
    let deviceToday = MoneyDates.localDate(millis: MemoirClock.millis(now), in: context.clock.deviceZone()) ?? today
    let (book, budgets, subscriptions, savings, settled) = try await context.stores.main.read { transaction in
      (
        try MoneyBook.load(from: transaction), try Budgets.live(in: transaction), try SubscriptionRecord.listing(in: transaction).entries.map(\.record),
        try SavingsDrawOptions.load(in: transaction, today: today), try BudgetCloseReads.settled(in: transaction, today: today, now: now)
      )
    }
    let categories = try CategoriesOverview.make(book, today: today).categories
    var overrides = [UUID: UUID]()
    for subscription in subscriptions { overrides[subscription.id] = subscription.budget }
    return MoneyOptions(
      home: book.settings?.defaultCurrency, enabled: book.settings?.enabledCurrencies ?? [], categories: categories, today: today, deviceToday: deviceToday,
      budgets: budgets,
      subscriptionBudgets: overrides, savings: savings, settledPeriods: settled,
      refundedMinor: book.refundedMinor, expenseDefaults: book.home.map { ExpenseDefaults(home: $0, budgets: budgets, expenses: book.expenses) })
  }

  static func budgets(in stores: MemoirStores) async throws -> Budgets {
    try await stores.main.read { transaction in try Budgets.live(in: transaction) }
  }

  /// The home currency and the ones enabled in Settings, with `current` first when an expense already holds another; every supported currency only
  /// before the vault has a home currency.
  func currencies(including current: CurrencyCode?) -> [CurrencyCode] {
    let offered = home.map { [$0] + enabled } ?? SettingsCurrencies.supported
    var ordered = [CurrencyCode]()
    for code in offered where !ordered.contains(code) && MoneyText.exponent(of: code) != nil {
      ordered.append(code)
    }
    guard let current, !ordered.contains(current) else { return ordered }
    return [current] + ordered
  }

  /// The currency a new expense dated `date` starts in: one the form offers, home before anything else.
  func defaultCurrency(on date: LocalDate) -> CurrencyCode {
    let offered = currencies(including: nil)
    return expenseDefaults?.currency(on: date, offered: offered) ?? home ?? offered.first ?? SettingsCurrencies.supported[0]
  }

  func categories(including selected: CategoryKey?) -> [CategoryEntry] {
    categories.filter { !$0.isArchived || $0.key == selected }
  }

  func name(of key: CategoryKey) -> String {
    MoneyLabels.categoryName(key, label: categories.first { $0.key == key }?.label)
  }
}
