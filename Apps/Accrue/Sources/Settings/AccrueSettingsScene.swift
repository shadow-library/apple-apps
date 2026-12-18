#if os(macOS)
  import ShadowAppShell
  import ShadowDesignSystem
  import SwiftUI

  struct AccrueSettingsScene: View {
    let vault: AccrueVaultModel
    let services: AIServices
    let sync: SyncRuntimes
    @Bindable var tabs: SettingsTabs

    var body: some View {
      TabView(selection: $tabs.selected) {
        Tab(value: SettingsTabs.Tab.ai) {
          AISettingsScene(services: services, store: vault.opened?.store)
        } label: {
          Label {
            Text("AI Settings", tableName: "AI")
          } icon: {
            Image(systemName: "sparkles")
          }
        }
        .accessibilityIdentifier(SettingsAccessibilityID.windowTabAi)
        Tab(value: SettingsTabs.Tab.sync) {
          NavigationStack {
            SyncSettingsView(sync: sync, keysRoute: $tabs.syncKeys)
          }
          .environment(sync)
          .shadowTheme()
          .frame(minWidth: 520, idealWidth: 600, minHeight: 480, idealHeight: 640)
        } label: {
          Label {
            Text("Sync", tableName: "Settings")
          } icon: {
            Image(systemName: "arrow.triangle.2.circlepath")
          }
        }
        .accessibilityIdentifier(SettingsAccessibilityID.windowTabSync)
        Tab(value: SettingsTabs.Tab.about) {
          NavigationStack {
            AboutView(identity: .accrue, disclosures: AboutDisclosure.accrue)
          }
          .shadowTheme()
          .frame(minWidth: 520, idealWidth: 600, minHeight: 480, idealHeight: 640)
        } label: {
          AboutLabel(identity: .accrue)
        }
        .accessibilityIdentifier(SettingsAccessibilityID.windowTabAbout)
      }
      .navigationTitle(Text("Settings", tableName: "Settings"))
      .onDisappear { tabs.syncKeys = nil }
    }
  }
#endif
