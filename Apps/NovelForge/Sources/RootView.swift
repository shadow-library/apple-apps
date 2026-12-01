import NovelForgeCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct RootView: View {
  let vault: NovelForgeVault
  @Environment(AdultConfirmationModel.self) private var adult

  var body: some View {
    Group {
      switch vault.state {
      case .opening:
        ShadowLoading(Text("Opening your library")).background(ShadowColor.surfaceApp)
      case .ready(let store):
        NovelForgeShell(store: store, ageGate: adult.gate, trustedClock: vault.trustedClock)
      case .locked:
        VaultLockedView { Task { await vault.open() } }
      case .failed(let error):
        VaultFailureView(error: error) { Task { await vault.open() } }
      }
    }
    .task { await vault.open() }
  }
}

struct VaultFailureView: View {
  let error: VaultOpenError
  let retry: () -> Void

  var detail: String { error.code }

  var body: some View {
    ShadowContentUnavailable(
      Text("Your library could not be opened"), kind: .error,
      message: Text("Nothing was changed. Try again, or restart the app."), identifier: LibraryAccessibilityID.vaultFailureUnavailable
    ) {
      Button(action: retry) { Text("Try Again") }.accessibilityIdentifier(LibraryAccessibilityID.vaultFailureTryAgain)
    }
    .overlay(alignment: .bottom) {
      Text(verbatim: detail)
        .accessibilityIdentifier(LibraryAccessibilityID.vaultFailureDetail)
        .shadowFont(.caption)
        .foregroundStyle(ShadowColor.textSecondary)
        .textSelection(.enabled)
        .padding(Spacing.space4)
    }
    .background(ShadowColor.surfaceApp)
  }
}

struct VaultLockedView: View {
  let retry: () -> Void

  var body: some View {
    ShadowContentUnavailable(
      Text("Unlock this device to open your library"), systemImage: "lock",
      message: Text("Your library opens as soon as this device has been unlocked once since it restarted."), identifier: LibraryAccessibilityID.vaultLockedUnavailable
    ) {
      Button(action: retry) { Text("Try Again") }.accessibilityIdentifier(LibraryAccessibilityID.vaultLockedTryAgain)
    }
    .background(ShadowColor.surfaceApp)
  }
}
