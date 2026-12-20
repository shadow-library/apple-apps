import AccrueCore
import Foundation
import Observation

/// The Filters sheet's copy of a list's filter: edited freely, and handed back only when the owner applies it.
@MainActor
@Observable
final class ExpenseFiltersDraft {
  enum DateChoice: String, CaseIterable, Hashable {
    case any
    case thisMonth
    case month
    case trip
    case range
  }

  let options: ExpenseFilterOptions
  let today: LocalDate
  let format: AmountFormat
  let locale: Locale
  var dateChoice: DateChoice
  var month: DateSpan?
  var trip: UUID?
  var from: LocalDate
  var through: LocalDate
  var currencies: Set<CurrencyCode>
  var budgets: Set<UUID>
  var categories: Set<CategoryKey>
  var kinds: Set<ExpenseKind>
  var amountComparison: ExpenseAmountBound.Comparison
  var amountCurrency: CurrencyCode
  var amountText: String

  init(_ filter: ExpenseFilter, options: ExpenseFilterOptions, today: LocalDate, locale: Locale) {
    self.options = options
    self.today = today
    self.locale = locale
    let format = AmountFormat(locale: locale)
    self.format = format
    let thisMonth = DateSpan.month(of: today)
    month = options.months.dropFirst().first ?? thisMonth
    trip = options.trips.first?.id
    from = thisMonth?.start ?? today
    through = today
    switch filter.dates {
    case .any:
      dateChoice = .any
    case .trip(let id):
      dateChoice = .trip
      trip = id
    case .span(let span) where span == thisMonth:
      dateChoice = .thisMonth
    case .span(let span) where span == DateSpan.month(of: span.start):
      dateChoice = .month
      month = span
    case .span(let span):
      dateChoice = .range
      from = span.start
      through = span.end
    }
    currencies = filter.currencies
    budgets = filter.budgets
    categories = filter.categories
    kinds = filter.kinds
    amountComparison = filter.amount?.comparison ?? .atLeast
    amountCurrency = filter.amount?.currency ?? options.currencies.first ?? options.budgets.first?.record.currency ?? SettingsCurrencies.supported[0]
    amountText = filter.amount.map { MoneyText.editable($0.minor, $0.currency, format: format) } ?? ""
  }

  /// The choices the dates offer: a trip only once there is one.
  var dateChoices: [DateChoice] {
    DateChoice.allCases.filter { $0 != .trip || !options.trips.isEmpty }
  }

  /// The currencies an amount can be compared in: those with expenses, else the one it starts in.
  var amountCurrencies: [CurrencyCode] {
    options.currencies.isEmpty ? [amountCurrency] : options.currencies
  }

  /// Nil while a custom range ends before it starts, or no month or trip is picked.
  var dates: ExpenseDates? {
    switch dateChoice {
    case .any: .any
    case .thisMonth: DateSpan.month(of: today).map(ExpenseDates.span)
    case .month: month.map(ExpenseDates.span)
    case .trip: trip.map(ExpenseDates.trip)
    case .range: DateSpan(start: from, end: through).map(ExpenseDates.span)
    }
  }

  var datesIssue: String? {
    guard dateChoice == .range, through < from else { return nil }
    return String(localized: "A range ends on or after the day it starts.", table: "Money")
  }

  /// Empty is no bound.
  var amount: Result<ExpenseAmountBound?, AmountInputRefusal> {
    guard !amountText.trimmingCharacters(in: .whitespaces).isEmpty else { return .success(nil) }
    do throws(AmountInputRefusal) {
      let minor = try AmountInput.boundedMinorUnits(amountText, currency: amountCurrency, format: format, allowsZero: true)
      return .success(ExpenseAmountBound(currency: amountCurrency, comparison: amountComparison, minor: minor))
    } catch {
      return .failure(error)
    }
  }

  var amountIssue: String? {
    guard case .failure(let refusal) = amount else { return nil }
    return MoneyLabels.amountIssue(refusal, currency: amountCurrency, format: format, locale: locale)
  }

  /// Nil while the dates or the amount do not read.
  var filter: ExpenseFilter? {
    guard let dates, case .success(let amount) = amount else { return nil }
    return ExpenseFilter(dates: dates, currencies: currencies, budgets: budgets, categories: categories, amount: amount, kinds: kinds)
  }

  var canApply: Bool { filter != nil }

  func toggle(_ currency: CurrencyCode) { currencies.formSymmetricDifference([currency]) }
  func toggle(budget: UUID) { budgets.formSymmetricDifference([budget]) }
  func toggle(_ category: CategoryKey) { categories.formSymmetricDifference([category]) }
  func toggle(_ kind: ExpenseKind) { kinds.formSymmetricDifference([kind]) }

  /// Any day, nothing else narrowing.
  func reset() {
    dateChoice = .any
    currencies = []
    budgets = []
    categories = []
    kinds = []
    amountText = ""
  }
}
