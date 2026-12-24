import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct FolioRootView: View {
  let vault: FolioVaultModel
  let holder: FolioServicesHolder
  let sync: SyncRuntimes
  let incoming: IncomingFiles
  /// Nil for a main window, which finds its own way back.
  let place: FolioPlace?
  @AppStorage(OnboardingAnswer.key) private var answer: String?
  @State private var mark = WindowMark()

  var body: some View {
    Group {
      switch vault.state {
      case .opening: opening
      case .ready(let workspace):
        if let services = holder.services, services.workspace.store === workspace.store {
          opened(services)
        } else {
          opening
        }
      case .locked: VaultLockedView { Task { await vault.open() } }
      case .failed(let error): VaultFailureView(error: error) { Task { await vault.open() } }
      }
    }
    .task { await vault.open() }
    .onOpenURL { url in incoming.receive(url, in: mark) }
  }

  @ViewBuilder
  private func opened(_ services: FolioServices) -> some View {
    if answer == nil {
      OnboardingView(services: services) { choice in answer = choice.rawValue }
    } else {
      FolioWindow(services: services, incoming: incoming, mark: mark, place: place)
        .id(ObjectIdentifier(services.workspace.store))
        .environment(services)
    }
  }

  private var opening: some View {
    ShadowLoading(Text("Opening your workspace", tableName: "App"))
      .fillingSurface()
      .accessibilityIdentifier(AppAccessibilityID.vaultOpening)
  }
}

/// Shown by the windows and by the Mac’s settings alike.
struct VaultFailureView: View {
  let error: VaultOpenError
  let retry: () -> Void

  var body: some View {
    ShadowContentUnavailable(
      Text("Your workspace could not be opened", tableName: "App"), kind: .error,
      message: Text("Nothing was changed. Try again, and restart the device if it keeps happening.", tableName: "App"), identifier: AppAccessibilityID.vaultFailure
    ) {
      Button(action: retry) { Text("Try Again", tableName: "App") }
        .buttonStyle(.borderedProminent)
        .accessibilityIdentifier(AppAccessibilityID.vaultFailureTryAgain)
    }
    .safeAreaInset(edge: .bottom) {
      Text(verbatim: error.code)
        .shadowFont(.caption)
        .foregroundStyle(ShadowColor.textSecondary)
        .textSelection(.enabled)
        .padding(Spacing.space4)
        .accessibilityIdentifier(AppAccessibilityID.vaultFailureCode)
    }
    .fillingSurface()
  }
}

private struct VaultLockedView: View {
  let retry: () -> Void

  var body: some View {
    ShadowContentUnavailable(
      Text("Unlock your device once", tableName: "App"), systemImage: "lock",
      message: Text("After a restart your workspace stays closed until the device has been unlocked.", tableName: "App"), identifier: AppAccessibilityID.vaultLocked
    ) {
      Button(action: retry) { Text("Try Again", tableName: "App") }
        .buttonStyle(.borderedProminent)
        .accessibilityIdentifier(AppAccessibilityID.vaultLockedTryAgain)
    }
    .fillingSurface()
  }
}
