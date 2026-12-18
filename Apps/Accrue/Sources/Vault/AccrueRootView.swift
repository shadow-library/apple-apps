import AccrueCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct AccrueRootView: View {
  let vault: AccrueVaultModel

  var body: some View {
    Group {
      switch vault.state {
      case .opening:
        ShadowLoading(Text("Opening your data", tableName: "Vault")).background(ShadowColor.surfaceApp)
          #if DEBUG
            .uiTestSeedingPlaceholder()
          #endif
      case .ready(let opened):
        let context = AccrueScreenContext(opened)
        AccrueOnboardingGate(context: context) { AccrueShell(context: context) }.id(ObjectIdentifier(opened.store))
      case .locked:
        AccrueVaultLockedView { Task { await vault.open() } }
      case .failed(let error):
        AccrueVaultFailureView(error: error) { Task { await vault.open() } }
      }
    }
    .task { await vault.open() }
  }
}

struct AccrueVaultFailureView: View {
  let error: VaultOpenError
  let retry: () -> Void

  var detail: String { error.code }

  var body: some View {
    ShadowContentUnavailable(
      Text("Your data could not be opened", tableName: "Vault"), kind: .error,
      message: Text("Nothing was changed. Try again, or restart the app.", tableName: "Vault"), identifier: VaultAccessibilityID.failureUnavailable
    ) {
      Button(action: retry) { Text("Try Again", tableName: "Vault") }.accessibilityIdentifier(VaultAccessibilityID.failureTryAgain)
    }
    .overlay(alignment: .bottom) {
      Text(verbatim: detail)
        .accessibilityIdentifier(VaultAccessibilityID.failureDetail)
        .shadowFont(.caption)
        .foregroundStyle(ShadowColor.textSecondary)
        .textSelection(.enabled)
        .padding(Spacing.space4)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(ShadowColor.surfaceApp)
  }
}

struct AccrueVaultLockedView: View {
  let retry: () -> Void

  var body: some View {
    ShadowContentUnavailable(
      Text("Unlock this device to open your data", tableName: "Vault"), systemImage: "lock",
      message: Text("Shadow Accrue opens your data as soon as this device has been unlocked once since it restarted.", tableName: "Vault"),
      identifier: VaultAccessibilityID.lockedUnavailable
    ) {
      Button(action: retry) { Text("Try Again", tableName: "Vault") }.accessibilityIdentifier(VaultAccessibilityID.lockedTryAgain)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(ShadowColor.surfaceApp)
  }
}

#Preview("Locked") {
  AccrueVaultLockedView {}.shadowTheme()
}

#Preview("Failed") {
  AccrueVaultFailureView(error: .openFailed("The database file is not readable.")) {}.shadowTheme()
}
