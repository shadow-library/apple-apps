import ReaderCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

@main
struct ReaderApp: App {
  #if os(macOS)
    @NSApplicationDelegateAdaptor(ReaderAppDelegate.self) private var delegate
  #else
    @UIApplicationDelegateAdaptor(ReaderAppDelegate.self) private var delegate
  #endif
  @Environment(\.scenePhase) private var scenePhase

  init() {
    #if DEBUG
      UITestMode.validateLaunch()
      ReaderUITestMode.validateScenario()
      UITestMode.current?.applyLaunchSettings()
    #endif
    #if os(macOS)
      NSWindow.allowsAutomaticWindowTabbing = false
    #endif
  }

  var body: some Scene {
    WindowGroup {
      ReaderRootView(vault: delegate.vault, location: delegate.location, sync: delegate.sync, services: delegate.services, opens: delegate.opens)
        .environment(delegate.sync)
        .task(id: delegate.vault.opened.map { ObjectIdentifier($0.stores.main) }) { await delegate.libraryOpened() }
        .shadowTheme()
        .appDefaults(.reader)
        .uiTestPresentation()
        #if os(macOS)
          .frame(minWidth: 800, minHeight: 560)
          .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
        #endif
    }
    .onChange(of: scenePhase, initial: true) { _, phase in
      Task { await delegate.sync.phaseChanged(phase) }
    }
    .commands { ReaderCommands() }
  }
}
