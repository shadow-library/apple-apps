import FolioCore
import ShadowAppShell
import ShadowStore
import ShadowSyncRuntime
import SwiftUI

#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

/// Owns the workspace and its sync for the life of the process, not of a window: a silent push may wake the app with no window open, and on the Mac quitting
/// must save and upload after every window has closed.
final class FolioAppDelegate: NSObject {
  static let pushDeadline = Duration.seconds(25)
  static let quitDeadline = Duration.seconds(3)

  let vault = FolioVaultModel.live()
  /// Sync always starts, but nothing is attached until the owner picks a storage: a workspace kept on this device is one that never did.
  let sync = SyncRuntimes.live(identity: .folio, attachesICloudOnFirstUse: false)
  private(set) lazy var holder = FolioServicesHolder(sync: sync)
  private(set) lazy var deletion = WorkspaceDeletion(vault: vault, sync: sync, holder: holder) { [weak self] in await self?.workspaceOpened() }
  let incoming = IncomingFiles()
  let settingsTabs = FolioAppDelegate.makeSettingsTabs()
  var scenePhase = ScenePhase.inactive
  private var observers: [any NSObjectProtocol] = []

  private static func makeSettingsTabs() -> SettingsTabs {
    let tabs = SettingsTabs()
    tabs.selected = .general
    return tabs
  }

  /// Runs whenever the open workspace changes: the services first, so that windows show it, then sync, and upkeep once that has looked at the storage. While the
  /// workspace is being deleted nothing may bring it back, so the deletion asks for this itself once it is over.
  func workspaceOpened() async {
    guard !deletion.isRunning else { return }
    guard let workspace = vault.opened else { return await holder.close() }
    let isNew = holder.services?.workspace.store !== workspace.store
    holder.open(workspace)
    await sync.launch(SyncedVault(primary: workspace.store, schemaFloor: FolioSchema.syncFloor), trustedClock: vault.trustedClock)
    if isNew { await OnboardingAnswer.askAgainIfLost(workspace, sync: sync) }
    // Another workspace may have been opened in its place while this one synced.
    if let services = holder.services, services.workspace.store === workspace.store { services.upkeep.beginSteps() }
  }

  /// For whoever needs the workspace without a window that opens it.
  func openAndSync() async {
    await vault.open()
    await workspaceOpened()
  }

  private func syncAfterPush() async -> Bool {
    var noticed = false
    _ = await SyncBackgroundWork.bounded(Self.pushDeadline) {
      await self.openAndSync()
      noticed = await self.sync.changeNotice()
    }
    return noticed
  }

  private func launched() {
    ImportFiles.clearLeftovers()
    DiagnosticsArchives.clearLeftovers(identity: .folio)
    AttachmentStore.clearLeftovers()
    TransferFolder.clearLeftovers()
  }

  private func observe(_ name: Notification.Name, _ handle: @escaping @MainActor () async -> Void) {
    observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in Task { @MainActor in await handle() } })
  }
}

#if os(macOS)
  extension FolioAppDelegate: NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
      launched()
      // With every window closed the app is still running, and an iCloud push is all that would bring it anything.
      Task { await sync.keepInFront(true) }
      observe(NSWindow.willCloseNotification) { await UnsavedWork.shared.finishAll(within: Self.quitDeadline) }
      observe(NSApplication.didBecomeActiveNotification) { [sync] in await sync.activated() }
      observe(NSWindow.didBecomeMainNotification) { [sync] in await sync.activated() }
      if SyncCapabilities.current.registersForRemoteNotifications { NSApplication.shared.registerForRemoteNotifications() }
    }

    func application(_ application: NSApplication, didReceiveRemoteNotification userInfo: [String: Any]) {
      Task { _ = await syncAfterPush() }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
      Compositions.shared.endAll()
      guard UnsavedWork.shared.hasWork || sync.status != .off else { return .terminateNow }
      Task { @MainActor in
        await UnsavedWork.shared.finishAll(within: Self.quitDeadline)
        await sync.uploadBeforeQuitting(within: Self.quitDeadline)
        sender.reply(toApplicationShouldTerminate: true)
      }
      return .terminateLater
    }
  }
#else
  extension FolioAppDelegate: UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
      launched()
      sync.refreshInBackground(opening: { [weak self] in await self?.openAndSync() }, settling: { [weak self] in await self?.holder.services?.upkeep.settle() })
      observe(UIApplication.protectedDataDidBecomeAvailableNotification) { [weak self] in
        guard let self else { return }
        await vault.protectedDataBecameAvailable()
        await workspaceOpened()
      }
      observers.append(
        NotificationCenter.default.addObserver(forName: UIScene.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] notification in
          guard let scene = notification.object as? UIScene else { return }
          // Not a moment later: a window that is closed is taken apart right after this.
          MainActor.assumeIsolated { self?.left(scene) }
        })
      if SyncCapabilities.current.registersForRemoteNotifications { application.registerForRemoteNotifications() }
      return true
    }

    /// On an iPad a window can go while another one stays in front. The app has not left then, and what was typed there would wait until it does.
    private func left(_ scene: UIScene) {
      Compositions.shared.endAll { ($0 as? UIView)?.window?.windowScene === scene }
      Task { await UnsavedWork.shared.flushBeforeSuspending() }
    }

    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any]) async -> UIBackgroundFetchResult {
      await syncAfterPush() ? .newData : .noData
    }
  }
#endif
