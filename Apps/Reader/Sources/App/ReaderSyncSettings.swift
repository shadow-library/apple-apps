import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// Settings › Sync. A library kept on this device has not started sync, so it offers to turn it on wherever sync can run in this process, and the shell's
/// Sync settings take over from there; the choice is this device's, like the welcome's.
struct ReaderSyncSettings: View {
  let location: LibraryLocationModel
  let sync: SyncRuntimes
  @State private var turnedOnHere = false

  var body: some View {
    Group {
      if location.syncs {
        SyncSettingsView(sync: sync, opensChoices: turnedOnHere)
      } else {
        ReaderSyncOffView(canTurnOn: !sync.isInert) {
          turnedOnHere = true
          location.choose(.synced)
        }
      }
    }
    .navigationTitle(Text("Sync", tableName: "App"))
  }
}

struct ReaderSyncOffView: View {
  let canTurnOn: Bool
  let turnOn: () -> Void

  var body: some View {
    ShadowContentUnavailable(
      Text("Sync is off", tableName: "App"), systemImage: "icloud.slash", message: message, identifier: AppAccessibilityID.syncOff
    ) {
      if canTurnOn {
        Button(action: turnOn) { Text("Turn On Sync", tableName: "App") }
          .buttonStyle(.shadowProminent)
          .controlSize(.large)
          .accessibilityIdentifier(AppAccessibilityID.syncTurnOn)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(ShadowColor.surfaceApp)
  }

  private var message: Text {
    guard canTurnOn else { return Text("This library stays on this device. Sync is not available to this copy of the app.", tableName: "App") }
    return Text(
      "This library stays on this device. Turn on sync to keep your place, bookmarks and shelves on your other devices; each device downloads the novels it needs.",
      tableName: "App")
  }
}

#Preview("Sync off") {
  ReaderSyncOffView(canTurnOn: true) {}.shadowTheme()
}
