import ReaderCore
import ShadowAppShell
import ShadowStore
import ShadowSyncRuntime
import SwiftUI

#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

/// Owns the library, this device's choice of where it lives and its sync for the life of the process, not of a window: a silent push may wake the app
/// with no window open, and on the Mac quitting must reach sync after every window has closed.
final class ReaderAppDelegate: NSObject {
  static let pushDeadline = Duration.seconds(25)
  static let quitDeadline = Duration.seconds(3)

  let vault = ReaderVaultModel.live()
  let sync = SyncRuntimes.live(identity: .reader)
  let location = LibraryLocationModel.live()
  private(set) lazy var services = ReaderServicesCache.live(sync: sync)
  let opens = PendingOpens()
  private var observers: [any NSObjectProtocol] = []

  override init() {
    super.init()
    location.chosen = { [weak self] _ in
      guard let self else { return }
      Task { await self.launchSync() }
    }
  }

  /// Only the main store syncs: the content store stays on each device (`Docs/reader-sync.md`), and a library kept on this device starts no sync at all,
  /// since the shell attaches iCloud on a first start.
  /// Called whenever the open library changes: its services first, so the window shows it, then sync.
  func libraryOpened() async {
    guard let opened = vault.opened else { return services.close() }
    services.open(opened)
    await launchSync()
  }

  func launchSync() async {
    guard location.syncs, let opened = vault.opened else { return }
    await sync.launch(SyncedVault(primary: opened.stores.main, schemaFloor: ReaderSchema.syncFloor), trustedClock: vault.trustedClock)
  }

  func openAndSync() async {
    await vault.open()
    await launchSync()
  }

  private func syncAfterPush() async -> Bool {
    guard location.syncs else { return false }
    var noticed = false
    _ = await SyncBackgroundWork.bounded(Self.pushDeadline) {
      await self.openAndSync()
      noticed = await self.sync.changeNotice()
    }
    return noticed
  }

  private func observe(_ name: Notification.Name, _ handle: @escaping @MainActor () async -> Void) {
    observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in Task { @MainActor in await handle() } })
  }
}

#if os(macOS)
  extension ReaderAppDelegate: NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
      DiagnosticsArchives.clearLeftovers(identity: .reader)
      observe(NSApplication.didBecomeActiveNotification) { [sync] in await sync.activated() }
      observe(NSWindow.didBecomeMainNotification) { [sync] in await sync.activated() }
      if SyncCapabilities.current.registersForRemoteNotifications { NSApplication.shared.registerForRemoteNotifications() }
    }

    func application(_ application: NSApplication, didReceiveRemoteNotification userInfo: [String: Any]) {
      Task { _ = await syncAfterPush() }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
      guard sync.status != .off else { return .terminateNow }
      Task { @MainActor in
        await sync.uploadBeforeQuitting(within: Self.quitDeadline)
        sender.reply(toApplicationShouldTerminate: true)
      }
      return .terminateLater
    }
  }
#else
  extension ReaderAppDelegate: UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
      DiagnosticsArchives.clearLeftovers(identity: .reader)
      observe(UIApplication.protectedDataDidBecomeAvailableNotification) { [weak self] in
        guard let self else { return }
        await vault.protectedDataBecameAvailable()
        await launchSync()
      }
      if SyncCapabilities.current.registersForRemoteNotifications { application.registerForRemoteNotifications() }
      return true
    }

    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any]) async -> UIBackgroundFetchResult {
      await syncAfterPush() ? .newData : .noData
    }
  }
#endif
