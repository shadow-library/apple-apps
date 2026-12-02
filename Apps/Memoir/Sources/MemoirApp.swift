import MemoirCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

@main
struct MemoirApp: App {
  static let mainWindow = "main"

  #if os(macOS)
    @NSApplicationDelegateAdaptor(MemoirAppDelegate.self) private var delegate
  #else
    @UIApplicationDelegateAdaptor(MemoirAppDelegate.self) private var delegate
  #endif
  @Environment(\.scenePhase) private var scenePhase
  @State private var settingsTabs = SettingsTabs()

  init() {
    #if DEBUG
      UITestMode.validateLaunch()
      MemoirUITestMode.applyLaunchSettings()
    #endif
    #if os(macOS)
      NSWindow.allowsAutomaticWindowTabbing = false
    #endif
  }

  private var windows: MemoirWindowRuntimes { delegate.windows }
  private var active: MemoirRuntimeSet { windows.active }

  var body: some Scene {
    WindowGroup(id: Self.mainWindow) {
      MemoirRootView(vault: active.vault)
        .id(ObjectIdentifier(active.vault))
        .environment(active.ai)
        .environment(active.sync)
        .environment(settingsTabs)
        .environment(windows.isDemo ? nil : delegate.reminders)
        .environment(windows.isDemo ? nil : delegate.rates)
        .environment(windows.isDemo ? nil : delegate.modules)
        .environment(active.insights)
        .environment(windows.isDemo ? nil : delegate.deletion)
        .diagnostics(.memoir(active.vault.opened, sync: active.sync, ai: active.ai))
        .vaultDeletionNotice(delegate.deletion)
        .syncSettingsSection { MemoirSyncSettingsSection(vault: active.vault) }
        .demoSession(delegate.demo, identity: .memoir)
        .loadsOpenRouterModels(active.ai)
        .task(id: active.vault.opened.map { ObjectIdentifier($0.stores.main) }) { await windows.activeVaultChanged() }
        .shadowTheme()
        .appDefaults(.memoir)
        .uiTestPresentation()
        #if os(macOS)
          .frame(minWidth: 800, minHeight: 560)
        #endif
    }
    .onChange(of: scenePhase, initial: true) { _, phase in
      Task { await windows.phaseChanged(phase) }
    }
    .commands { MemoirCommands() }
    #if os(macOS)
      Settings {
        MemoirSettingsScene(
          vault: active.vault, services: active.ai, sync: active.sync, effects: windows.isDemo ? nil : delegate.modules, tabs: settingsTabs
        )
        .diagnostics(.memoir(active.vault.opened, sync: active.sync, ai: active.ai))
        .demoOffer(delegate.demo)
        .appDefaults(.memoir)
        .uiTestPresentation()
      }
      .windowResizability(.contentMinSize)
    #endif
  }
}
