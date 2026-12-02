import Foundation
import MemoirCore

/// A reading's total as this form can take it, or why it is left out.
nonisolated enum ReceiptSuggestedTotal: Sendable, Equatable {
  case amount(MoneyAmount)
  /// The reply gave none, or one that could mean more than one total.
  case unreadable
  /// The receipt names a currency this expense cannot be in.
  case unusableCurrency(CurrencyCode)
  /// The total has more decimal places than its currency.
  case tooPrecise(CurrencyCode)
  /// The total is larger than Memoir tracks.
  case aboveMaximum
}

/// The values of a reading this form can take: the total in a currency it offers with that currency's places and within the amounts Memoir tracks, a
/// date not after the latest it allows, a category it lists. The total and its currency go together, so the form never switches currency without the
/// amount; the rest is left out rather than forced in.
nonisolated struct ReceiptSuggestion: Sendable, Equatable {
  let total: ReceiptSuggestedTotal
  let occurredOn: LocalDate?
  let merchant: String?
  let category: CategoryKey?
  /// The reading is unsure, or its total could not be used.
  let needsReview: Bool

  var amount: MoneyAmount? { if case .amount(let amount) = total { amount } else { nil } }

  var isEmpty: Bool { amount == nil && occurredOn == nil && merchant == nil && category == nil }
}

extension ExpenseForm {
  /// A reading's total has a full stop and no grouping, whatever the owner's locale.
  private nonisolated static let readingFormat = AmountFormat(decimalSeparator: ".", groupingSeparator: nil)

  func suggestion(from reading: ReceiptReading) -> ReceiptSuggestion {
    let total = suggestedTotal(from: reading)
    let isLeftOut = if case .amount = total { false } else { true }
    return ReceiptSuggestion(
      total: total, occurredOn: reading.date.flatMap { $0 <= latestDate ? $0 : nil }, merchant: reading.merchant,
      category: reading.category.flatMap { key in categories.contains { $0.key == key } ? key : nil },
      needsReview: reading.needsReview || isLeftOut)
  }

  private func suggestedTotal(from reading: ReceiptReading) -> ReceiptSuggestedTotal {
    guard let text = reading.total.text else { return .unreadable }
    let code = reading.currency ?? currency
    guard code == currency || (canChangeCurrency && currencies.contains(code)) else { return .unusableCurrency(code) }
    do throws(AmountInputRefusal) {
      return .amount(MoneyAmount(amountMinor: try AmountInput.boundedMinorUnits(text, currency: code, format: Self.readingFormat), currency: code))
    } catch {
      switch error {
      case .tooPrecise: return .tooPrecise(code)
      case .aboveMaximum, .outOfRange: return .aboveMaximum
      case .empty, .negative, .unexpectedCharacter, .repeatedDecimalSeparator, .misplacedGrouping, .unknownCurrency, .notAboveZero: return .unreadable
      }
    }
  }

  /// Fills the form from the reading; the owner still saves it themselves, and the expense is then saved as scanned.
  func use(_ suggestion: ReceiptSuggestion) {
    if let amount = suggestion.amount {
      select(amount.currency)
      amountText = MoneyText.editable(amount.amountMinor, amount.currency, format: format)
    }
    if let date = suggestion.occurredOn { occurredOn = date }
    if let merchant = suggestion.merchant { self.merchant = merchant }
    if let category = suggestion.category { self.category = category }
    receipt?.scanUsed()
    edited()
  }
}
