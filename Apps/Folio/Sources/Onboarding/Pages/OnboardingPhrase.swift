import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// Offered once a storage is connected and nobody has made a recovery phrase for what is in it.
struct OnboardingPhrase: View {
  let model: OnboardingModel
  let sync: SyncRuntimes
  @State private var isSettingUp = false

  var body: some View {
    OnboardingPage(
      systemImage: "key.horizontal", title: Text("Keep a way back in", tableName: "Onboarding"),
      message: Text(
        "Your synced workspace is encrypted with keys that only your devices have. If you ever lose all of your devices, a recovery phrase is the only way to open it again.",
        tableName: "Onboarding"),
      identifier: OnboardingAccessibilityID.phraseTitle
    ) {
      Text("It is a list of words to write down and keep somewhere safe. You can also make one later in the sync settings.", tableName: "Onboarding")
        .shadowFont(.callout)
        .foregroundStyle(ShadowColor.textSecondary)
        .fixedSize(horizontal: false, vertical: true)
    } actions: {
      Button {
        isSettingUp = true
      } label: {
        Text("Set Up Recovery Phrase", tableName: "Onboarding").frame(maxWidth: .infinity)
      }
      .buttonStyle(.shadowFilled)
      .keyboardShortcut(.defaultAction)
      .accessibilityIdentifier(OnboardingAccessibilityID.phraseSetUp)
      Button {
        model.skipPhrase()
      } label: {
        Text("Not Now", tableName: "Onboarding").frame(maxWidth: .infinity)
      }
      .buttonStyle(.shadowBordered)
      .accessibilityIdentifier(OnboardingAccessibilityID.phraseNotNow)
    }
    .sheet(isPresented: $isSettingUp) {
      Task { await model.phraseClosed() }
    } content: {
      SyncSheet(sync: sync, start: .phraseSetup)
    }
  }
}
