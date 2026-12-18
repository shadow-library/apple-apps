import Foundation
import ShadowCore
import ShadowStore

public enum FinanceError: ShadowError, Equatable, Hashable {
  case unknownCurrency(CurrencyCode)
  case currencyMismatch(CurrencyCode, CurrencyCode)
  case overflow
  case rateNotPositive(DecimalText)
  case rateOutOfRange(DecimalText)
  case negativeBudget(Int64)
  case amountNotPositive(Int64)
  case amountAboveMaximum(maximumMinor: Int64)
  case rateAboveMaximum(DecimalText)
  case unknownFrequency(String)
  case customIntervalNotPositive(Int)
  case billingDayOutOfRange(Int)
  case dateOutOfRange
  case subscriptionAbsent(UUID)
  case categoryPermanent(CategoryKey)
  case expenseFieldFixed(String)
  case expenseAbsent(UUID)
  case expenseExists(UUID)
  case refundExceedsAmount(refund: Int64, amount: Int64)
  case refundNotPositive(Int64)
  case nothingToRefund(UUID)
  case budgetAbsent(UUID)
  case budgetExists(UUID)
  case homeBudgetFixed
  case budgetFieldFixed(String)
  case budgetNameRequired
  case budgetLimitRequired
  case negativeLimit(Int64)
  case invalidTripDates
  case tripsOverlap(UUID)
  case tripLimitLocked
  case tripStartFixed
  case tripStartTooEarly(earliest: LocalDate)
  case limitChangedThisMonth
  /// An ended period of the budget waits for its close, which judges it against the limit it had; the edit would change that limit.
  case limitFixedUntilClosed(periodStart: LocalDate)
  /// The expense would move into another budget period that has already closed, where it would count nowhere.
  case periodClosed(periodStart: LocalDate)
  /// The trip's end would move across days of a period that has already closed, the trip's own included.
  case tripDaysClosed(periodStart: LocalDate)
  case currencyTaken(CurrencyCode)
  case settingsAbsent
  case goalAbsent(UUID)
  case goalExists(UUID)
  case goalNameRequired
  case goalSymbolRequired
  case goalTargetNotPositive(Int64)
  case goalTargetDatePassed(earliest: LocalDate)
  case goalLimitReached(maximum: Int)
  case goalNotActive(UUID)
  case goalNotPurchased(UUID)
  case coolingOffNotMet(buyFrom: LocalDate)
  case presetNameRequired
  case presetAbsent(UUID)
  case presetExists(UUID)
  case presetFieldFixed(String)
  case presetLimitReached(maximum: Int)
  case quantityOutOfRange(Int)
  case savingsNotPositive(Int64)
  case savingsExceedsAmount(savings: Int64, amount: Int64)
  case notOneOff(thresholdMinor: Int64?)
  case savingsInsufficient(availableMinor: Int64)
  case savingsAwaitingRate
  case unreadable(EntityRef)
  case store(String)
  case recordWrite(String)

  public var code: String {
    switch self {
    case .unknownCurrency: "accrue_finance.unknown_currency"
    case .currencyMismatch: "accrue_finance.currency_mismatch"
    case .overflow: "accrue_finance.overflow"
    case .rateNotPositive: "accrue_finance.rate_not_positive"
    case .rateOutOfRange: "accrue_finance.rate_out_of_range"
    case .negativeBudget: "accrue_finance.negative_budget"
    case .amountNotPositive: "accrue_finance.amount_not_positive"
    case .amountAboveMaximum: "accrue_finance.amount_above_maximum"
    case .rateAboveMaximum: "accrue_finance.rate_above_maximum"
    case .unknownFrequency: "accrue_finance.unknown_frequency"
    case .customIntervalNotPositive: "accrue_finance.custom_interval_not_positive"
    case .billingDayOutOfRange: "accrue_finance.billing_day_out_of_range"
    case .dateOutOfRange: "accrue_finance.date_out_of_range"
    case .subscriptionAbsent: "accrue_finance.subscription_absent"
    case .categoryPermanent: "accrue_finance.category_permanent"
    case .expenseFieldFixed: "accrue_finance.expense_field_fixed"
    case .expenseAbsent: "accrue_finance.expense_absent"
    case .expenseExists: "accrue_finance.expense_exists"
    case .refundExceedsAmount: "accrue_finance.refund_exceeds_amount"
    case .refundNotPositive: "accrue_finance.refund_not_positive"
    case .nothingToRefund: "accrue_finance.nothing_to_refund"
    case .budgetAbsent: "accrue_finance.budget_absent"
    case .budgetExists: "accrue_finance.budget_exists"
    case .homeBudgetFixed: "accrue_finance.home_budget_fixed"
    case .budgetFieldFixed: "accrue_finance.budget_field_fixed"
    case .budgetNameRequired: "accrue_finance.budget_name_required"
    case .budgetLimitRequired: "accrue_finance.budget_limit_required"
    case .negativeLimit: "accrue_finance.negative_limit"
    case .invalidTripDates: "accrue_finance.invalid_trip_dates"
    case .tripsOverlap: "accrue_finance.trips_overlap"
    case .tripLimitLocked: "accrue_finance.trip_limit_locked"
    case .tripStartFixed: "accrue_finance.trip_start_fixed"
    case .tripStartTooEarly: "accrue_finance.trip_start_too_early"
    case .limitChangedThisMonth: "accrue_finance.limit_changed_this_month"
    case .limitFixedUntilClosed: "accrue_finance.limit_fixed_until_closed"
    case .periodClosed: "accrue_finance.period_closed"
    case .tripDaysClosed: "accrue_finance.trip_days_closed"
    case .currencyTaken: "accrue_finance.currency_taken"
    case .settingsAbsent: "accrue_finance.settings_absent"
    case .goalAbsent: "accrue_finance.goal_absent"
    case .goalExists: "accrue_finance.goal_exists"
    case .goalNameRequired: "accrue_finance.goal_name_required"
    case .goalSymbolRequired: "accrue_finance.goal_symbol_required"
    case .goalTargetNotPositive: "accrue_finance.goal_target_not_positive"
    case .goalTargetDatePassed: "accrue_finance.goal_target_date_passed"
    case .goalLimitReached: "accrue_finance.goal_limit_reached"
    case .goalNotActive: "accrue_finance.goal_not_active"
    case .goalNotPurchased: "accrue_finance.goal_not_purchased"
    case .coolingOffNotMet: "accrue_finance.cooling_off_not_met"
    case .presetNameRequired: "accrue_finance.preset_name_required"
    case .presetAbsent: "accrue_finance.preset_absent"
    case .presetExists: "accrue_finance.preset_exists"
    case .presetFieldFixed: "accrue_finance.preset_field_fixed"
    case .presetLimitReached: "accrue_finance.preset_limit_reached"
    case .quantityOutOfRange: "accrue_finance.quantity_out_of_range"
    case .savingsNotPositive: "accrue_finance.savings_not_positive"
    case .savingsExceedsAmount: "accrue_finance.savings_exceeds_amount"
    case .notOneOff: "accrue_finance.not_one_off"
    case .savingsInsufficient: "accrue_finance.savings_insufficient"
    case .savingsAwaitingRate: "accrue_finance.savings_awaiting_rate"
    case .unreadable: "accrue_finance.unreadable"
    case .store: "accrue_finance.store"
    case .recordWrite: "accrue_finance.record_write"
    }
  }

  public var errorDescription: String? {
    switch self {
    case .unknownCurrency(let code): "\(code) is not an ISO 4217 currency with minor units."
    case .currencyMismatch(let first, let second): "\(first) and \(second) amounts cannot be added without a conversion."
    case .overflow: "The amount does not fit in 64-bit minor units."
    case .rateNotPositive(let rate): "An exchange rate must be above zero, not \(rate)."
    case .rateOutOfRange(let rate):
      "The exchange rate \(rate) needs more than \(ExchangeRate.maximumScale) decimal places or 18 significant digits."
    case .negativeBudget(let amount): "A monthly budget is zero or more, not \(amount)."
    case .amountNotPositive(let amount): "An amount is above zero, not \(amount)."
    case .amountAboveMaximum(let maximum): "An amount is at most \(maximum) minor units."
    case .rateAboveMaximum(let rate): "The exchange rate \(rate) has more than \(RateInput.maximumWholeDigits) digits before the decimal separator."
    case .unknownFrequency(let frequency): "\"\(frequency)\" is not a billing frequency this version knows."
    case .customIntervalNotPositive(let days): "A custom billing interval is one day or more, not \(days)."
    case .billingDayOutOfRange(let day): "Billing day \(day) is not between 1 and 31."
    case .dateOutOfRange: "The date falls outside the years 0000 to 9999."
    case .subscriptionAbsent(let id): "Subscription \(id.lowercasedString) is not in the vault."
    case .categoryPermanent(let key): "Category \(key.key) is always available and cannot be archived."
    case .expenseFieldFixed(let field): "An expense's \(field) cannot change after it is written; record a new expense instead."
    case .expenseAbsent(let id): "Expense \(id.lowercasedString) is not in the vault."
    case .expenseExists(let id): "Expense \(id.lowercasedString) already exists."
    case .refundExceedsAmount(let refund, let amount): "A refund of \(refund) is more than the \(amount) the expense still holds."
    case .refundNotPositive(let refund): "A refund is above zero, not \(refund)."
    case .nothingToRefund(let id): "Expense \(id.lowercasedString) has nothing left to refund."
    case .budgetAbsent(let id): "Budget \(id.lowercasedString) is not in the vault."
    case .budgetExists(let id): "Budget \(id.lowercasedString) already exists."
    case .homeBudgetFixed: "Home is always kept, monthly and in the currency it was created in; it cannot be deleted, renamed or moved."
    case .budgetFieldFixed(let field): "A budget's \(field) cannot change after it is created."
    case .budgetNameRequired: "A budget other than Home needs a name."
    case .budgetLimitRequired: "A budget needs a limit."
    case .negativeLimit(let amount): "A budget's limit and one-off threshold are zero or more, not \(amount)."
    case .invalidTripDates: "A trip ends on or after the day it starts."
    case .tripsOverlap(let id): "The trip shares a day with trip \(id.lowercasedString)."
    case .tripLimitLocked: "A trip's limit cannot be raised once the trip has started."
    case .tripStartFixed: "A trip that has started keeps its first day."
    case .tripStartTooEarly(let earliest): "A trip starts on \(earliest) or later."
    case .limitChangedThisMonth: "This month's limit has already changed; a raise waits until next month."
    case .limitFixedUntilClosed(let start): "The period from \(start) has ended but is not closed yet; its limit cannot change until it closes."
    case .periodClosed(let start): "The period from \(start) has closed; an expense cannot move into it."
    case .tripDaysClosed(let start): "A trip cannot take in or give back days of the period from \(start), which has closed."
    case .currencyTaken(let code): "There is already a monthly budget in \(code)."
    case .settingsAbsent: "The vault has no account settings yet, so it has no home currency."
    case .goalAbsent(let id): "Savings goal \(id.lowercasedString) is not in the vault."
    case .goalExists(let id): "Savings goal \(id.lowercasedString) already exists."
    case .goalNameRequired: "A savings goal needs a name."
    case .goalSymbolRequired: "A savings goal needs a symbol."
    case .goalTargetNotPositive(let amount): "A savings goal's target is above zero, not \(amount)."
    case .goalTargetDatePassed(let earliest): "A savings goal's target date is \(earliest) or later."
    case .goalLimitReached(let maximum): "At most \(maximum) savings goals can be active at once."
    case .goalNotActive(let id): "Savings goal \(id.lowercasedString) is no longer active."
    case .goalNotPurchased(let id): "No expense buys savings goal \(id.lowercasedString) yet."
    case .coolingOffNotMet(let buyFrom): "A savings goal can be bought from \(buyFrom), once its cooling-off has passed."
    case .presetNameRequired: "An expense preset needs a name."
    case .presetAbsent(let id): "Expense preset \(id.lowercasedString) is not in the vault."
    case .presetExists(let id): "Expense preset \(id.lowercasedString) already exists."
    case .presetFieldFixed(let field): "An expense preset's \(field) cannot change after it is created."
    case .presetLimitReached(let maximum): "At most \(maximum) expense presets can be kept."
    case .quantityOutOfRange(let quantity): "A preset is logged \(ExpensePresetQuantity.range.lowerBound) to \(ExpensePresetQuantity.range.upperBound) at a time, not \(quantity)."
    case .savingsNotPositive(let amount): "The part paid from savings is above zero, not \(amount)."
    case .savingsExceedsAmount(let savings, let amount): "\(savings) from savings is more than the expense's \(amount)."
    case .notOneOff(let threshold?): "Only a one-off of at least \(threshold) can be paid from savings."
    case .notOneOff(nil): "Only a one-off can be paid from savings, and this budget has no one-off threshold yet."
    case .savingsInsufficient(let available): "Savings can cover at most \(available) now."
    case .savingsAwaitingRate: "The amount paid from savings waits for an exchange rate."
    case .unreadable(let ref): "\(ref.kind)/\(ref.key) cannot be read."
    case .store(let reason): "The store failed: \(reason)"
    case .recordWrite(let reason): "The record write was refused: \(reason)"
    }
  }

  init(_ error: StoreError) {
    if case .aborted(let inner as FinanceError) = error {
      self = inner
    } else {
      self = .store(error.description)
    }
  }

  init(_ error: AccrueRecordError) {
    switch error {
    case .store(let inner): self.init(inner)
    case .unreadable(let ref, _): self = .unreadable(ref)
    default: self = .recordWrite(error.description)
    }
  }
}
