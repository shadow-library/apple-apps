import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// Where the workspace is kept. The shell's chooser brings its own heading, choices and Continue.
struct OnboardingStorage: View {
  let model: OnboardingModel
  let sync: SyncRuntimes

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space5) {
        if let failure = model.failure {
          ShadowCallout(Text(verbatim: failure.headline), message: failure.detail.map { Text(verbatim: $0) }, intent: .danger, identifier: OnboardingAccessibilityID.storageFailure)
          {
            Button {
              Task { await model.goOn() }
            } label: {
              Text("Try Again", tableName: "Onboarding")
            }
            .accessibilityIdentifier(OnboardingAccessibilityID.storageTryAgain)
          }
        }
        ShadowCallout(
          Text("Already use Shadow Folio on another device?", tableName: "Onboarding"),
          message: Text("Choose the storage that device syncs with, and your workspace opens here too.", tableName: "Onboarding"), intent: .neutral,
          systemImage: "macbook.and.iphone", identifier: OnboardingAccessibilityID.storageOtherDevice)
        SyncStorageChooser(sync: sync) { choice in Task { await model.stored(choice) } }
      }
      .padding(.horizontal, Spacing.space6)
      .padding(.vertical, Spacing.space8)
      .frame(maxWidth: ShadowMetrics.readableWidth)
      .frame(maxWidth: .infinity)
    }
    .scrollDismissesKeyboard(.interactively)
    .disabled(model.isWorking)
    .fillingSurface()
  }
}
