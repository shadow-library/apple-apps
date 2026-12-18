import AccrueCore
import Foundation
import ShadowAI
import ShadowAppShell

extension ConsentDisclosure {
  nonisolated static let accrueInsights = disclosure(
    InsightConsent.call, title: { String(localized: "Your spending, budgets and savings", table: "AI") },
    explanation: { provider in
      String(
        localized:
          "To answer a question, Shadow Accrue sends it with your expenses and their merchants, your budgets, your subscriptions and your savings goals to \(provider). The notes on your expenses and the photos of your receipts are never sent. \(provider) processes what it gets under its own terms.",
        table: "AI")
    })

  nonisolated static let accrue = [accrueInsights, accrueReceipts]

  nonisolated private static func disclosure(
    _ requirement: AIConsentRequirement, title: @escaping @Sendable () -> String, explanation: @escaping @Sendable (String) -> String
  ) -> ConsentDisclosure {
    ConsentDisclosure(id: requirement.disclosure, dataClass: requirement.dataClass, title: title, explanation: explanation)
  }
}

extension AIServices {
  /// AccrueCore screens no request, so no route gets a request guard; its insights check what comes back.
  static func accrue(defaults: UserDefaults? = nil) -> AIServices {
    live(identity: .accrue, disclosures: ConsentDisclosure.accrue, requestGuard: { _ in nil }, defaults: defaults)
  }

  /// The app's own: the owner's live services, or under a UI test the scripted route (`accrueApp(in:defaults:)`).
  static func accrueApp() -> AIServices {
    #if DEBUG
      accrueApp(in: AccrueUITestMode.current)
    #else
      accrue()
    #endif
  }
}
