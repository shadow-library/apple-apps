import AccrueCore
import Foundation
import ShadowAppShell
import ShadowSyncRuntime
import SwiftUI

#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

/// Owns the vault, its reminders, its sync, the AI services and the demo for the life of the process rather than of a window: a silent
/// push may wake the app with no window to open them, and on the Mac quitting must reach them after every window has closed.
final class AccrueAppDelegate: NSObject {
  static let pushDeadline = Duration.seconds(25)
  static let quitDeadline = Duration.seconds(3)

  let vault = AccrueVaultModel.live()
  let sync = SyncRuntimes.live(identity: .accrue)
  let ai = AIServices.accrueApp()
  let reminders = ReminderScheduler.live()
  let rates = AccrueRates.live()
  let closer = BudgetPeriodCloser()
  lazy var insights = AccrueInsights(ai: ai, trustedClock: vault.trustedClock)
  lazy var deletion = AccrueVaultDeletion(vault: vault, sync: sync, reminders: reminders, insights: insights, rates: rates, closer: closer) { [weak self] in
    await self?.vaultChanged()
  }
  let demo = AccrueDemoEnvironment.session()
  private(set) lazy var windows = AccrueWindowRuntimes(
    owner: AccrueRuntimeSet(vault: vault, ai: ai, sync: sync, insights: insights, rates: rates, closer: closer),
    demo: demo,
    ownerVaultChanged: { [weak self] in await self?.vaultChanged() })
  private var observers: [any NSObjectProtocol] = []

  /// Opens the vault if no window has yet, then starts what follows it and its sync; both wait for a call already in flight.
  func openAndSync() async {
    await vault.open()
    await vaultChanged()
  }

  func vaultChanged() async {
    reminders.follow(vault.opened)
    rates.follow(vault.opened.map(AccrueScreenContext.init))
    closer.follow(vault.opened)
    guard let opened = vault.opened else { return await insights.follow(nil) }
    await sync.launch(SyncedVault(primary: opened.store, schemaFloor: AccrueSchema.syncFloor), trustedClock: vault.trustedClock)
    await insights.follow(opened)
  }

  private func syncAfterPush() async -> Bool {
    var noticed = false
    _ = await SyncBackgroundWork.bounded(Self.pushDeadline) {
      await self.openAndSync()
      noticed = await self.sync.changeNotice()
    }
    return noticed
  }

  private func observe(_ name: Notification.Name, in center: NotificationCenter = .default, _ handle: @escaping @MainActor () async -> Void) {
    observers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in Task { @MainActor in await handle() } })
  }
}

#if os(macOS)
  extension AccrueAppDelegate: NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
      AccrueExports.clearLeftovers()
      AccrueRestores.clearLeftovers()
      DiagnosticsArchives.clearLeftovers(identity: .accrue)
      Task { await demo.launched() }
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
  extension AccrueAppDelegate: UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
      AccrueExports.clearLeftovers()
      AccrueRestores.clearLeftovers()
      DiagnosticsArchives.clearLeftovers(identity: .accrue)
      Task { await demo.launched() }
      observe(UIApplication.protectedDataDidBecomeAvailableNotification) { [weak self] in
        guard let self else { return }
        await vault.protectedDataBecameAvailable()
        await vaultChanged()
      }
      if SyncCapabilities.current.registersForRemoteNotifications { application.registerForRemoteNotifications() }
      return true
    }

    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any]) async -> UIBackgroundFetchResult {
      await syncAfterPush() ? .newData : .noData
    }
  }
#endif
