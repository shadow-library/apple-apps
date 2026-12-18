import AccrueCore
import Foundation
import ShadowAppShell
import ShadowCore
import ShadowStore

enum WritingErrors {
  static func presented(_ error: any Error) -> PresentedError? {
    presented(error, savings: nil)
  }

  /// With the currencies only the expense form knows, a refusal of a draw on savings names the one-off threshold and what is available.
  static func presented(_ error: any Error, savings: SavingsAmounts?) -> PresentedError? {
    if let savings, let headline = savingsHeadline(for: error, amounts: savings, locale: .autoupdatingCurrent) {
      return PresentedError(headline: headline, detail: (error as? any ShadowError)?.code)
    }
    guard !isCancellation(error) else { return nil }
    if let headline = headline(for: error) { return PresentedError(headline: headline, detail: (error as? any ShadowError)?.code) }
    if let store = storeFailure(of: error) { return PresentedError(store) }
    return PresentedError(headline: PresentedError.genericHeadline, detail: (error as? any ShadowError)?.code)
  }

  /// With the budgets only a budget form knows, a refused overlap names the trip it shares a day with.
  static func presented(_ error: any Error, budgetName: (UUID) -> String?) -> PresentedError? {
    guard case .tripsOverlap(let other)? = financeRefusal(error), let name = budgetName(other) else { return presented(error) }
    let headline = String(localized: "This trip shares a day with \(name). Change the dates so they don’t overlap.", table: "Writing")
    return PresentedError(headline: headline, detail: (error as? any ShadowError)?.code)
  }

  static func headline(for error: any Error) -> String? {
    switch error {
    case let error as AccrueWriteError:
      switch error {
      case .finance(let error): headline(for: error)
      case .record(let error): headline(for: error)
      case .clock(let error): headline(for: error)
      case .store, .cancelled: nil
      }
    case let error as FinanceError:
      switch error {
      case .expenseFieldFixed: String(localized: "A saved expense’s currency can’t be changed. Delete it and add it again.", table: "Writing")
      case .subscriptionAbsent: String(localized: "That subscription no longer exists.", table: "Writing")
      case .categoryPermanent: String(localized: "Uncategorized and Subscriptions are always kept, so they can’t be archived.", table: "Writing")
      case .budgetAbsent: String(localized: "That’s no longer available.", table: "Writing")
      case .homeBudgetFixed: String(localized: "Home is always kept as a monthly budget in your home currency.", table: "Writing")
      case .budgetFieldFixed: String(localized: "A budget’s currency and kind can’t be changed. Make a new budget instead.", table: "Writing")
      case .budgetNameRequired: String(localized: "Give the budget a name.", table: "Writing")
      case .budgetLimitRequired: String(localized: "Set a limit for the budget.", table: "Writing")
      case .invalidTripDates: String(localized: "A trip ends on or after the day it starts.", table: "Writing")
      case .tripsOverlap: String(localized: "Trips can’t share a day. Change the dates so they don’t overlap.", table: "Writing")
      case .tripLimitLocked: String(localized: "A trip’s limit can’t be raised once the trip has started.", table: "Writing")
      case .tripStartFixed: String(localized: "A trip that has started keeps its first day.", table: "Writing")
      case .tripStartTooEarly(let earliest):
        String(localized: "A trip can start on \(MoneyDates.text(earliest, locale: .autoupdatingCurrent)) at the earliest.", table: "Writing")
      case .limitChangedThisMonth: String(localized: "This month’s limit has already changed. Raise it again next month.", table: "Writing")
      case .limitFixedUntilClosed: String(localized: "An earlier period hasn’t closed yet, so the limit can’t change until it has.", table: "Writing")
      case .periodClosed: String(localized: "That period has already closed, so the expense can’t move into it.", table: "Writing")
      case .tripDaysClosed: String(localized: "That period has already closed, so the trip can’t take in or give back its days.", table: "Writing")
      case .amountNotPositive: String(localized: "An amount has to be more than zero.", table: "Writing")
      case .amountAboveMaximum: String(localized: "That amount is larger than Shadow Accrue tracks.", table: "Writing")
      case .rateAboveMaximum: String(localized: "That exchange rate is larger than Shadow Accrue accepts.", table: "Writing")
      case .refundExceedsAmount: String(localized: "That refund is more than what’s left on the expense.", table: "Writing")
      case .refundNotPositive: String(localized: "A refund has to be more than zero.", table: "Writing")
      case .nothingToRefund: String(localized: "There’s nothing left to refund on this expense.", table: "Writing")
      case .currencyTaken: String(localized: "There’s already a monthly budget in that currency.", table: "Writing")
      case .settingsAbsent: String(localized: "Choose your home currency first.", table: "Writing")
      case .goalNameRequired: String(localized: "Give the goal a name.", table: "Writing")
      case .presetNameRequired: String(localized: "Give the preset a name.", table: "Writing")
      case .presetFieldFixed: String(localized: "A preset’s currency can’t be changed. Make a new preset instead.", table: "Writing")
      case .presetLimitReached: String(localized: "That’s the most presets Shadow Accrue can keep. Delete one first.", table: "Writing")
      case .quantityOutOfRange: String(localized: "Choose how many, from 1 to 99.", table: "Writing")
      case .goalSymbolRequired: String(localized: "Pick a symbol for the goal.", table: "Writing")
      case .goalTargetNotPositive: String(localized: "A goal’s target has to be more than zero.", table: "Writing")
      case .goalTargetDatePassed: String(localized: "A goal’s target date can’t be in the past.", table: "Writing")
      case .goalLimitReached: String(localized: "You can have up to 3 goals at once. Finish or set one aside first.", table: "Writing")
      case .goalNotActive: String(localized: "That goal is no longer active.", table: "Writing")
      case .goalNotPurchased: String(localized: "Pick this goal on the expense that bought it first.", table: "Writing")
      case .coolingOffNotMet(let buyFrom):
        String(
          localized: "This goal can be bought from \(MoneyDates.text(buyFrom, locale: .autoupdatingCurrent)), a few days after it was made.", table: "Writing")
      case .savingsNotPositive: String(localized: "The part from savings has to be more than zero.", table: "Writing")
      case .savingsExceedsAmount: String(localized: "The part from savings can’t be more than the expense.", table: "Writing")
      case .notOneOff: String(localized: "Savings are for one-off purchases, and this expense is below this budget’s one-off amount.", table: "Writing")
      case .savingsInsufficient: String(localized: "Your savings can’t cover that much right now.", table: "Writing")
      case .savingsAwaitingRate: String(localized: "This needs an exchange rate before it can be paid from savings.", table: "Writing")
      case .goalAbsent, .presetAbsent, .expenseAbsent: String(localized: "That’s no longer available.", table: "Writing")
      case .unreadable, .store, .recordWrite: PresentedError.storeHeadline
      case .unknownCurrency, .currencyMismatch, .overflow, .rateNotPositive, .rateOutOfRange, .negativeBudget, .unknownFrequency, .customIntervalNotPositive,
        .billingDayOutOfRange, .dateOutOfRange, .expenseExists, .budgetExists, .negativeLimit, .goalExists, .presetExists:
        invalidDetails
      }
    case let error as AccrueRecordError:
      switch error {
      case .absent: String(localized: "That’s no longer available.", table: "Writing")
      case .conflictingItem: String(localized: "It was changed somewhere else first.", table: "Writing")
      case .firstWriterField, .identityChanged: invalidDetails
      case .unreadable: PresentedError.storeHeadline
      case .store: nil
      }
    case is CalendarError:
      String(localized: "The date on this device is outside the years Shadow Accrue can record. Check the device’s date and time.", table: "Writing")
    default:
      nil
    }
  }

  static func savingsHeadline(for error: any Error, amounts: SavingsAmounts, locale: Locale) -> String? {
    switch financeRefusal(error) {
    case .notOneOff(let threshold?)?:
      let amount = MoneyText.formatted(threshold, amounts.budget, locale: locale)
      return String(localized: "Savings are for one-off purchases: in this budget, \(amount) or more.", table: "Writing")
    case .savingsInsufficient(let available)?:
      return String(localized: "Your savings can cover up to \(MoneyText.formatted(available, amounts.home, locale: locale)) right now.", table: "Writing")
    default:
      return nil
    }
  }

  private static func financeRefusal(_ error: any Error) -> FinanceError? {
    switch error {
    case let error as FinanceError: error
    case AccrueWriteError.finance(let error): error
    default: nil
    }
  }

  private static var invalidDetails: String { String(localized: "Some of the details weren’t valid.", table: "Writing") }

  private static func isCancellation(_ error: any Error) -> Bool {
    switch error {
    case is CancellationError, AccrueWriteError.cancelled: true
    case let error as StoreError: AccrueWriteError(error).isCancelled
    default: storeFailure(of: error).map { AccrueWriteError($0).isCancelled } ?? false
    }
  }

  private static func storeFailure(of error: any Error) -> StoreError? {
    switch error {
    case let error as StoreError: error
    case let error as any DomainFailure: error.storeFailure
    default: nil
    }
  }
}

/// The currencies a refused draw on savings counts in: the one-off threshold in the expense's budget's, what is available in the home currency.
nonisolated struct SavingsAmounts: Equatable, Sendable {
  let budget: CurrencyCode
  let home: CurrencyCode
}

extension AccrueWriteError {
  fileprivate var isCancelled: Bool {
    guard case .cancelled = self else { return false }
    return true
  }
}
