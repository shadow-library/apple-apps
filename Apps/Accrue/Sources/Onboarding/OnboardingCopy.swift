import Foundation

enum OnboardingCopy {
  static func title(_ step: OnboardingStep) -> String {
    switch step {
    case .basics: String(localized: "Your money basics", table: "Onboarding")
    case .budget: String(localized: "Your Home budget", table: "Onboarding")
    case .ready: String(localized: "Ready", table: "Onboarding")
    }
  }

  static func subtitle(_ step: OnboardingStep) -> String {
    switch step {
    case .basics: String(localized: "The currency you count in, and where your days begin.", table: "Onboarding")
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
    case .ready: String(localized: "Everything except your home currency can be changed later.", table: "Onboarding")
    }
  }
}
