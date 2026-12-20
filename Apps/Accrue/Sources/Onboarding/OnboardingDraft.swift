import AccrueCore
import Foundation

nonisolated enum OnboardingStep: Hashable, Sendable, CaseIterable {
  case basics
  case budget
  case ready
}

nonisolated enum OnboardingProblem: Equatable, Sendable {
  case budgetAmount(AmountInputRefusal)
  case budgetZero
}

/// Everything the steps decide; nothing is written until the last one.
nonisolated struct OnboardingDraft: Hashable, Sendable {
  /// The first budget's; other currencies come with budgets added later.
  var currency: CurrencyCode
  var timeZone: String
  var budgetText = ""
  let format: AmountFormat

  init(currency: CurrencyCode, timeZone: String, format: AmountFormat) {
    self.currency = currency
    self.timeZone = timeZone
    self.format = format
  }

  /// The budget's limit in its currency's minor units, read exactly through `AmountInput`; an empty field leaves it without a limit until one is set.
  var budgetLimit: Result<Int64?, AmountInputRefusal> {
    let trimmed = budgetText.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return .success(nil) }
    return Result { () throws(AmountInputRefusal) in try AmountInput.boundedMinorUnits(trimmed, currency: currency, format: format, allowsZero: true) }
  }

  var limitMinor: Int64? {
    guard case .success(let limit) = budgetLimit else { return nil }
    return limit
  }

  func problem(at step: OnboardingStep) -> OnboardingProblem? {
    guard step == .budget else { return nil }
    return switch budgetLimit {
    case .failure(let refusal): .budgetAmount(refusal)
    case .success(.some(0)): .budgetZero
    case .success: nil
    }
  }

  var isComplete: Bool { OnboardingStep.allCases.allSatisfy { problem(at: $0) == nil } }

  var settings: AccountSettingsRecord { AccountSettingsRecord(timeZone: timeZone) }

  var budget: BudgetDraft { BudgetDraft(name: nil, currency: currency, limitMinor: limitMinor, period: .monthly) }
}
