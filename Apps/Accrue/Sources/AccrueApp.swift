import AccrueCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

@main
struct AccrueApp: App {
  static let mainWindow = "main"

  #if os(macOS)
    @NSApplicationDelegateAdaptor(AccrueAppDelegate.self) private var delegate
  #else
    @UIApplicationDelegateAdaptor(AccrueAppDelegate.self) private var delegate
  #endif
  @Environment(\.scenePhase) private var scenePhase
  @State private var settingsTabs = SettingsTabs()

  init() {
    #if DEBUG
      UITestMode.validateLaunch()
      AccrueUITestMode.applyLaunchSettings()
    #endif
    #if os(macOS)
      NSWindow.allowsAutomaticWindowTabbing = false
    #endif
  }

  private var windows: AccrueWindowRuntimes { delegate.windows }
  private var active: AccrueRuntimeSet { windows.active }

  var body: some Scene {
    WindowGroup(id: Self.mainWindow) {
      AccrueRootView(vault: active.vault)
        .id(ObjectIdentifier(active.vault))
        .environment(active.ai)
        .environment(active.sync)
        .environment(settingsTabs)
        .environment(windows.isDemo ? nil : delegate.reminders)
        .environment(windows.isDemo ? nil : delegate.rates)
        .environment(active.insights)
        .environment(windows.isDemo ? nil : delegate.deletion)
        .diagnostics(.accrue(active.vault.opened, sync: active.sync, ai: active.ai))
        .vaultDeletionNotice(delegate.deletion)
        .demoSession(delegate.demo, identity: .accrue)
        .loadsOpenRouterModels(active.ai)
        .task(id: active.vault.opened.map { ObjectIdentifier($0.store) }) { await windows.activeVaultChanged() }
        .shadowTheme()
        .appDefaults(.accrue)
        .uiTestPresentation()
        #if os(macOS)
          .frame(minWidth: 800, minHeight: 560)
        #endif
    }
    .onChange(of: scenePhase, initial: true) { _, phase in
      Task { await windows.phaseChanged(phase) }
    }
    .commands { AccrueCommands() }
    #if os(macOS)
      Settings {
        AccrueSettingsScene(vault: active.vault, services: active.ai, sync: active.sync, tabs: settingsTabs)
          .diagnostics(.accrue(active.vault.opened, sync: active.sync, ai: active.ai))
          .demoOffer(delegate.demo)
          .appDefaults(.accrue)
          .uiTestPresentation()
      }
      .windowResizability(.contentMinSize)
    #endif
  }
}
