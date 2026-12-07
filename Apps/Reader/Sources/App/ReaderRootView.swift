import ReaderCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// Opens the library, asks this device where it lives the first time, then shows the window's screens for it.
struct ReaderRootView: View {
  let vault: ReaderVaultModel
  let location: LibraryLocationModel
  let sync: SyncRuntimes
  let services: ReaderServicesCache
  let opens: PendingOpens

  var body: some View {
    Group {
      switch vault.state {
      case .opening:
        opening
      case .ready(let opened):
        if location.choice == nil {
          LibraryWelcomeView(isICloudAvailable: location.isICloudAvailable) { location.choose($0) }
        } else {
          if let services = services.services(for: opened) {
            ReaderWindow(services: services, location: location, sync: sync, opens: opens).id(ObjectIdentifier(opened.stores.main))
          } else {
            opening
          }
        }
      case .locked:
        ReaderVaultLockedView { Task { await vault.open() } }
      case .failed(let error):
        ReaderVaultFailureView(error: error) { Task { await vault.open() } }
      }
    }
    .task { await vault.open() }
    .onOpenURL { url in opens.receive(url) }
  }

  private var opening: some View {
    ShadowLoading(Text("Opening your library", tableName: "App"))
      .background(ShadowColor.surfaceApp)
      .accessibilityIdentifier(AppAccessibilityID.vaultOpening)
  }
}

struct ReaderVaultFailureView: View {
  let error: VaultOpenError
  let retry: () -> Void

  var body: some View {
    ShadowContentUnavailable(
      Text("Your library could not be opened", tableName: "App"), kind: .error,
      message: Text("Nothing was changed. Try again, or restart the app.", tableName: "App"), identifier: AppAccessibilityID.vaultFailure
    ) {
      Button(action: retry) { Text("Try Again", tableName: "App") }.accessibilityIdentifier(AppAccessibilityID.vaultFailureTryAgain)
    }
    .overlay(alignment: .bottom) {
      Text(verbatim: error.code)
        .accessibilityIdentifier(AppAccessibilityID.vaultFailureCode)
        .shadowFont(.caption)
        .foregroundStyle(ShadowColor.textSecondary)
        .textSelection(.enabled)
        .padding(Spacing.space4)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(ShadowColor.surfaceApp)
  }
}

struct ReaderVaultLockedView: View {
  let retry: () -> Void

  var body: some View {
    ShadowContentUnavailable(
      Text("Unlock this device to open your library", tableName: "App"), systemImage: "lock",
      message: Text("Shadow Reader opens your library as soon as this device has been unlocked once since it restarted.", tableName: "App"),
      identifier: AppAccessibilityID.vaultLocked
    ) {
      Button(action: retry) { Text("Try Again", tableName: "App") }.accessibilityIdentifier(AppAccessibilityID.vaultLockedTryAgain)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(ShadowColor.surfaceApp)
  }
}

#Preview("Locked") {
  ReaderVaultLockedView {}.shadowTheme()
}

#Preview("Failed") {
  ReaderVaultFailureView(error: .openFailed("The database file is not readable.")) {}.shadowTheme()
}
