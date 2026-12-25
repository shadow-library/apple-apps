import Foundation

enum OnboardingCopy {
  static func title(_ step: OnboardingStep) -> String {
    switch step {
    case .sync: String(localized: "Sync your devices", table: "Onboarding")
    case .basics: String(localized: "Your first budget", table: "Onboarding")
    case .budget: String(localized: "Your monthly budget", table: "Onboarding")
    case .ready: String(localized: "Ready", table: "Onboarding")
    }
  }

  static func subtitle(_ step: OnboardingStep) -> String {
    switch step {
    case .sync: String(localized: "Use the same data everywhere, or keep it on this device.", table: "Onboarding")
    case .basics: String(localized: "The currency your bank account is in.", table: "Onboarding")
    case .budget: String(localized: "A limit for each month, or none yet.", table: "Onboarding")
    case .ready: String(localized: "Check it once, then start logging.", table: "Onboarding")
    }
  }

  static func problem(_ problem: OnboardingProblem, in draft: OnboardingDraft) -> String {
    switch problem {
    case .budgetAmount(let refusal): MoneyLabels.amountIssue(refusal, typed: draft.budgetText, currency: draft.currency, format: draft.format)
    case .budgetZero: String(localized: "Enter a limit above zero, or leave it empty for no limit yet.", table: "Onboarding")
    }
  }

  static func footNote(_ step: OnboardingStep) -> String {
    switch step {
    case .sync: String(localized: "You can turn sync on or off later in Settings.", table: "Onboarding")
    case .basics, .budget: String(localized: "Nothing is saved until the last step.", table: "Onboarding")
    case .ready: String(localized: "You can add budgets and change your limit later.", table: "Onboarding")
    }
  }
}
