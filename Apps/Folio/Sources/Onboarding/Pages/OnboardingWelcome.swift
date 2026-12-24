import ShadowDesignSystem
import SwiftUI

struct OnboardingWelcome: View {
  let start: () -> Void

  var body: some View {
    ShadowWelcome(
      mark: Image("AppMark"), title: Text("Welcome to Shadow Folio", tableName: "Onboarding"),
      features: [
        ShadowWelcomeFeature(
          id: "pages", systemImage: "doc.richtext", title: Text("Pages for everything", tableName: "Onboarding"),
          message: Text("Notes, plans and lists, with pages inside pages and pictures, tables and to-dos on them.", tableName: "Onboarding")),
        ShadowWelcomeFeature(
          id: "databases", systemImage: "tablecells", title: Text("Databases in the way you look at them", tableName: "Onboarding"),
          message: Text("See the same things as a table, a board, a calendar or a timeline.", tableName: "Onboarding")),
        ShadowWelcomeFeature(
          id: "own", systemImage: "lock", title: Text("Yours alone", tableName: "Onboarding"),
          message: Text("Your workspace is on your device and works offline. It syncs only through a storage you choose, encrypted.", tableName: "Onboarding")),
      ],
      note: Text("No account, no ads and no tracking.", tableName: "Onboarding"), identifier: OnboardingAccessibilityID.welcomeTitle
    ) {
      Button(action: start) { Text("Get Started", tableName: "Onboarding").frame(maxWidth: .infinity) }
        .buttonStyle(.shadowFilled)
        .keyboardShortcut(.defaultAction)
        .accessibilityIdentifier(OnboardingAccessibilityID.welcomeStart)
    }
  }
}
