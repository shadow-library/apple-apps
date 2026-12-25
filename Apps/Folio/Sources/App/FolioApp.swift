import FolioCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

@main
struct FolioApp: App {
  static let mainWindow = "workspace"
  static let pageWindow = "page"

  #if os(macOS)
    @NSApplicationDelegateAdaptor(FolioAppDelegate.self) private var delegate
  #else
    @UIApplicationDelegateAdaptor(FolioAppDelegate.self) private var delegate
  #endif
  @Environment(\.scenePhase) private var scenePhase

  init() {
    #if DEBUG
      UITestMode.validateLaunch()
      FolioUITestMode.validateScenario()
      UITestMode.current?.applyLaunchSettings()
    #endif
    #if os(macOS)
      NSWindow.allowsAutomaticWindowTabbing = false
    #endif
  }

  var body: some Scene {
    WindowGroup(id: Self.mainWindow) {
      root(opening: nil)
        #if os(macOS)
          .frame(minWidth: 820, minHeight: 560)
          .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
        #endif
    }
    .onChange(of: scenePhase, initial: true) { _, phase in
      delegate.scenePhase = phase
      Task {
        if phase == .background { Compositions.shared.endAll() }
        if phase != .active { await UnsavedWork.shared.flushBeforeSuspending() }
        // Saving takes a while, and sync must not stop for a phase the app has left meanwhile.
        if delegate.scenePhase == phase { await delegate.sync.phaseChanged(phase) }
      }
    }
    .commands { FolioCommands(holder: delegate.holder) }

    WindowGroup(id: Self.pageWindow, for: FolioPlace.self) { $place in
      root(opening: place ?? .home)
        #if os(macOS)
          .frame(minWidth: 480, minHeight: 400)
        #else
          // Only the Mac closes these windows with the workspace. Here one may be the only one, so it goes home instead of to a page that is gone.
          .onChange(of: delegate.deletion.deletions) { place = .home }
        #endif
    }
    #if os(macOS)
      .defaultSize(width: 760, height: 820)
    #endif

    #if os(macOS)
      Settings {
        FolioSettingsScene(vault: delegate.vault, holder: delegate.holder, sync: delegate.sync, tabs: delegate.settingsTabs) { await delegate.openAndSync() }
          .environment(delegate.settingsTabs)
          .environment(delegate.sync)
          .environment(delegate.deletion)
          .deletionNotice(delegate.deletion)
          .appAppearance()
          .appDefaults(.folio)
          .uiTestPresentation()
      }
      .windowResizability(.contentMinSize)
    #endif
  }

  private func root(opening place: FolioPlace?) -> some View {
    FolioRootView(vault: delegate.vault, holder: delegate.holder, sync: delegate.sync, incoming: delegate.incoming, place: place)
      .environment(delegate.sync)
      .environment(delegate.settingsTabs)
      .environment(delegate.deletion)
      #if os(iOS)
        .deletionNotice(delegate.deletion)
      #endif
      .appAppearance()
      .task(id: delegate.vault.opened.map { ObjectIdentifier($0.store) }) { await delegate.workspaceOpened() }
      .shadowTheme()
      .appDefaults(.folio)
      .uiTestPresentation()
  }
}
