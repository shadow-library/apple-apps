import ShadowAppShell
import SwiftUI

extension SettingsTabs.Tab {
  static let general = Self("general")
  static let data = Self("data")
  static let recovery = Self("recovery")
}

#if os(macOS)
  import FolioCore
  import ShadowDesignSystem

  /// The Mac’s settings window. It outlives the workspace, so what belongs to one shows only while one is open and set up.
  struct FolioSettingsScene: View {
    let vault: FolioVaultModel
    let holder: FolioServicesHolder
    let sync: SyncRuntimes
    @Bindable var tabs: SettingsTabs
    let open: () async -> Void
    @AppStorage(OnboardingAnswer.key) private var answer: String?

    private var services: FolioServices? {
      guard answer != nil, let services = holder.services, services.workspace.store === vault.opened?.store else { return nil }
      return services
    }

    var body: some View {
      TabView(selection: $tabs.selected) {
        tab(.general, .general) { SettingsPageView(page: .general) }
        Tab(value: SettingsTabs.Tab.sync) {
          NavigationStack {
            SyncSettingsView(sync: sync, keysRoute: $tabs.syncKeys)
          }
          .syncSettingsSection { if let services { MissingFilesSection(services: services) } }
          .settingsPane()
        } label: {
          Label(title: { Text(SettingsPage.sync.title) }, icon: { Image(systemName: SettingsPage.sync.systemImage) })
        }
        .accessibilityIdentifier(SettingsAccessibilityID.tab(SettingsTabs.Tab.sync.id))
        tab(.data, .data) { SettingsPageView(page: .data) }
        tab(.recovery, .recovery) { SettingsPageView(page: .recovery) }
        Tab(value: SettingsTabs.Tab.about) {
          NavigationStack {
            SettingsPageView(page: .about)
          }
          .diagnostics(services.map(DiagnosticsSources.folio))
          .settingsPane()
        } label: {
          AboutLabel(identity: .folio)
        }
        .accessibilityIdentifier(SettingsAccessibilityID.tab(SettingsTabs.Tab.about.id))
      }
      .navigationTitle(Text("Settings", tableName: "Settings"))
      // The main windows may all be closed, or may never have been open.
      .task { await open() }
      .onDisappear { tabs.syncKeys = nil }
    }

    private func tab(_ tab: SettingsTabs.Tab, _ page: SettingsPage, @ViewBuilder content: @escaping () -> some View) -> some TabContent<SettingsTabs.Tab> {
      Tab(value: tab) {
        Group {
          if let services {
            WorkspaceTab(services: services, content: content).id(ObjectIdentifier(services.workspace.store))
          } else if let failure = vault.failure {
            VaultFailureView(error: failure) { Task { await open() } }
          } else {
            NoWorkspace(isSetUp: answer != nil)
          }
        }
        .settingsPane()
      } label: {
        Label(title: { Text(page.title) }, icon: { Image(systemName: page.systemImage) })
      }
      .accessibilityIdentifier(SettingsAccessibilityID.tab(tab.id))
    }
  }

  /// One tab with its own stack. Pages of the workspace open in windows of their own.
  private struct WorkspaceTab<Content: View>: View {
    let services: FolioServices
    @ViewBuilder let content: () -> Content
    @State private var window = FolioWindowModel()
    @Environment(\.openWindow) private var openWindow

    var body: some View {
      NavigationStack {
        content().folioDestinations()
      }
      .hostsWindow(window, services: services) { place in openWindow(id: FolioApp.pageWindow, value: place) }
    }
  }

  private struct NoWorkspace: View {
    let isSetUp: Bool
    @Environment(\.openWindow) private var openWindow
    @Environment(WorkspaceDeletion.self) private var deletion: WorkspaceDeletion?

    var body: some View {
      if isSetUp || deletion?.isRunning == true {
        ShadowLoading(Text("Opening your workspace", tableName: "Settings"))
      } else {
        ShadowContentUnavailable(
          Text("Set up your workspace first", tableName: "Settings"), systemImage: "square.stack",
          message: Text("Choose in the main window where to keep it and how to begin.", tableName: "Settings"), identifier: SettingsAccessibilityID.windowSetUp
        ) {
          Button {
            openWindow(id: FolioApp.mainWindow)
          } label: {
            Text("Open Shadow Folio", tableName: "Settings")
          }
          .buttonStyle(.shadowFilled)
          .accessibilityIdentifier(SettingsAccessibilityID.windowOpen)
        }
      }
    }
  }

  extension View {
    fileprivate func settingsPane() -> some View { settingsWindowPane().shadowTheme().frame(minWidth: 560, idealWidth: 640, minHeight: 480, idealHeight: 640) }
  }
#endif
