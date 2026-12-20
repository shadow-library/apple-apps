import Foundation

enum OnboardingCopy {
  static func title(_ step: OnboardingStep) -> String {
    switch step {
    case .basics: String(localized: "Your first budget", table: "Onboarding")
    case .budget: String(localized: "Your monthly budget", table: "Onboarding")
    case .ready: String(localized: "Ready", table: "Onboarding")
    }
  }

  static func subtitle(_ step: OnboardingStep) -> String {
    switch step {
    case .basics: String(localized: "Its currency, and where your days begin.", table: "Onboarding")
    case .budget: String(localized: "A limit for each month, or none yet.", table: "Onboarding")
    case .ready: String(localized: "Check it once, then start logging.", table: "Onboarding")
    }
  }

  static func problem(_ problem: OnboardingProblem, in draft: OnboardingDraft) -> String {
    switch problem {
    case .budgetAmount(let refusal): MoneyLabels.amountIssue(refusal, currency: draft.currency, format: draft.format)
    case .budgetZero: String(localized: "Enter a limit above zero, or leave it empty for no limit yet.", table: "Onboarding")
    }
  }

  static func footNote(_ step: OnboardingStep) -> String {
    switch step {
    case .basics, .budget: String(localized: "Nothing is saved until the last step.", table: "Onboarding")
    case .ready: String(localized: "You can add budgets and change your limit later.", table: "Onboarding")
    }
  }
}
