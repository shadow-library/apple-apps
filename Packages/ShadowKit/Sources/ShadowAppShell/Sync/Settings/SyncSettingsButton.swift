import ShadowCore
import ShadowSyncRuntime
import SwiftUI

/// Opens the sync settings, or, named after a drive that needs its owner to sign in again, opens them for that.
struct SyncSettingsButton: View {
  var signsInTo: SyncProviderKind?
  #if os(macOS)
    @Environment(SettingsTabs.self) private var tabs
    @Environment(\.openSettings) private var openSettings
  #else
    @Environment(SyncRuntimes.self) private var sync
    @State private var isPresented = false
  #endif

  var body: some View {
    #if os(macOS)
      Button {
        tabs.selected = .sync
        tabs.syncKeys = nil
        openSettings()
      } label: {
        label
      }
      .shellID(signsInTo == nil ? .syncSettingsButton : .syncSettingsButtonSignIn)
    #else
      Button {
        isPresented = true
      } label: {
        label
      }
      .shellID(signsInTo == nil ? .syncSettingsButton : .syncSettingsButtonSignIn)
      .sheet(isPresented: $isPresented) { SyncSettingsSheet(sync: sync) }
    #endif
  }

  private var label: some View {
    Label {
      if let signsInTo {
        Text("Sign In to \(SyncProviderOption.name(of: signsInTo)) Again", tableName: "SyncSettings", bundle: .module)
      } else {
        Text("Sync Settings", tableName: "SyncSettings", bundle: .module)
      }
    } icon: {
      Image(systemName: signsInTo == nil ? "arrow.triangle.2.circlepath" : "person.badge.key")
    }
  }
}

#if !os(macOS)
  struct SyncSettingsSheet: View {
    let sync: SyncRuntimes
    @Environment(\.dismiss) private var dismiss

    var body: some View {
      NavigationStack {
        SyncSettingsView(sync: sync)
          .navigationTitle(Text("Sync", tableName: "SyncSettings", bundle: .module))
          .toolbar {
            ToolbarItem(placement: .confirmationAction) {
              Button {
                dismiss()
              } label: {
                Text("Done", tableName: "SyncSettings", bundle: .module)
              }
              .shellID(.syncSettingsSheetDone)
            }
          }
      }
    }
  }
#endif
