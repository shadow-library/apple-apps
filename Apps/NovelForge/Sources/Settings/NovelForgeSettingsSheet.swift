#if !os(macOS)
  import ShadowAppShell
  import ShadowDesignSystem
  import ShadowStore
  import SwiftUI

  struct NovelForgeSettingsSheet: View {
    let store: VaultStore
    @Environment(AIServices.self) private var services
    @Environment(SyncRuntimes.self) private var sync
    @Environment(\.dismiss) private var dismiss

    var body: some View {
      NavigationStack {
        List {
          NavigationLink {
            AISettingsView(services: services, store: store).navigationTitle(Text("AI Settings", tableName: "Settings"))
          } label: {
            Label(title: { Text("AI Settings", tableName: "Settings") }, icon: { Image(systemName: "sparkles") })
          }
          .accessibilityIdentifier(SettingsAccessibilityID.settingsAI)
          NavigationLink {
            SyncSettingsView(sync: sync).navigationTitle(Text("Sync", tableName: "Settings"))
          } label: {
            Label(title: { Text("Sync", tableName: "Settings") }, icon: { Image(systemName: "arrow.triangle.2.circlepath") })
          }
          .accessibilityIdentifier(SettingsAccessibilityID.settingsSync)
          if !services.isDemo {
            UnrestrictedWritingLink()
            DevicesAndWorkerLink(store: store)
          }
          NavigationLink {
            AboutView(identity: .novelForge, disclosures: AboutDisclosure.novelForge)
          } label: {
            AboutLabel(identity: .novelForge)
          }
          .accessibilityIdentifier(SettingsAccessibilityID.settingsAbout)
        }
        .shadowListStyle(.grouped)
        .navigationTitle(Text("Settings", tableName: "Settings"))
        .toolbar {
          ToolbarItem(placement: .confirmationAction) {
            Button {
              dismiss()
            } label: {
              Text("Done", tableName: "Settings")
            }
            .accessibilityIdentifier(SettingsAccessibilityID.settingsDone)
          }
        }
      }
    }
  }
#endif
