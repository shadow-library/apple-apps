import Foundation
import Observation
import ShadowSyncRuntime

/// Where an owner chose to keep what the app holds.
public enum SyncStorageChoice: Equatable, Sendable {
  case thisDevice
  case connected(SyncProviderKind)
}

/// Choosing a storage before any is used: one card is picked, and going on runs the same connect pass as Sync Settings until the vault is attached. A choice made
/// before the app was stopped, or by iCloud attaching on its own, is offered as made.
@MainActor
@Observable
final class SyncStorageChooserModel {
  enum Selection: Hashable {
    case thisDevice
    case storage(SyncProviderKind)
  }

  enum Readiness: Equatable {
    /// The vault or its sync is still opening.
    case starting
    case ready
    /// No storage can be used, and why.
    case refused(String)
  }

  let sync: SyncRuntimes
  private(set) var readiness = Readiness.starting
  /// The storage the vault syncs with already.
  private(set) var attached: SyncProviderKind?
  private(set) var selection: Selection?
  private(set) var connect: SyncConnectModel?
  private(set) var isStaying = false
  /// The owner wants another storage than the connected one, and is asked before that one is given up.
  var isAskingToDisconnect = false
  private(set) var isDisconnecting = false
  private var ownFailure: PresentedError?

  init(sync: SyncRuntimes) {
    self.sync = sync
  }

  private var words: SyncSettingsErrors { SyncSettingsErrors(app: sync.identity) }

  var options: [SyncProviderOption] {
    guard let wiring = sync.wiring else { return SyncProviderOption.all(hasICloud: true) }
    return SyncProviderOption.all(hasICloud: wiring.cloudKit != nil, registrations: wiring.drives.registrations)
  }

  /// Why a storage cannot be chosen; nil when it can.
  func refusal(of option: SyncProviderOption) -> String? {
    if case .refused(let reason) = readiness { return reason }
    return option.reason(app: sync.identity)
  }

  func isEnabled(_ option: SyncProviderOption) -> Bool { readiness == .ready && refusal(of: option) == nil }

  /// The pass has left the cards for a step of its own.
  var isConnecting: Bool { connect.map { $0.step != .choosing } ?? false }

  var failure: PresentedError? { ownFailure ?? connect?.failure }

  var canContinue: Bool {
    guard !isStaying, !isDisconnecting, connect?.isWorking != true else { return false }
    return attached != nil || (selection == .thisDevice ? !attachesOnItsOwn || readiness != .starting : selection != nil)
  }

  /// Turning sync off takes the runtime that runs it.
  var canDisconnect: Bool { attached != nil && !isDisconnecting && sync.runtime != nil }

  /// Staying on this device then has to turn sync off, which only a runtime can.
  private var attachesOnItsOwn: Bool { sync.wiring.map { $0.attachesICloudOnFirstUse && $0.cloudKit != nil } ?? false }

  func refresh() async {
    guard !sync.isInert else {
      return refuse(String(localized: "Sync does not run in this copy of \(sync.identity.displayName).", table: "SyncSettings", bundle: .module))
    }
    guard let wiring = sync.wiring else {
      return refuse(String(localized: "Sync cannot run on this device right now.", table: "SyncSettings", bundle: .module))
    }
    if let runtime = sync.runtime, await !runtime.keychainUsable() { return refuse(words.teamlessHeadline) }
    let record: SyncLocationRecord
    do throws(SyncLocationError) {
      record = try wiring.locationStore().load()
    } catch {
      return refuse(words.presented(error, kind: nil).headline)
    }
    if record == .turnedOff(.newerFormat) { return refuse(SyncLocationText(app: sync.identity).offReason(.newerFormat)) }
    readiness = sync.runtime == nil ? .starting : .ready
    guard case .attached(let location) = record else {
      attached = nil
      isAskingToDisconnect = false
      return
    }
    guard isOvertaken else { return }
    leave()
    attached = location.kind
  }

  /// A storage was connected elsewhere, as in another window, so what this pass still asks could only be refused. One at work ends by itself, and one that has finished
  /// connected the storage.
  private var isOvertaken: Bool {
    switch connect?.step {
    case nil, .choosing, .s3Form, .signIn, .discovered, .confirmingMove: true
    case .working, .finished: false
    }
  }

  func select(_ selection: Selection) {
    guard !isConnecting, !isStaying else { return }
    if case .storage(let kind) = selection, !options.contains(where: { $0.kind == kind && isEnabled($0) }) { return }
    self.selection = selection
    ownFailure = nil
    connect?.failure = nil
  }

  /// Goes on with the picked card. The choice, once it is made; nil while the storage still has something to ask, and when one turns out to be connected already, which
  /// is shown first.
  func proceed() async -> SyncStorageChoice? {
    guard canContinue, !isConnecting else { return nil }
    let shown = attached
    await refresh()
    guard shown == attached, !isConnecting else { return nil }
    if let attached { return .connected(attached) }
    switch selection {
    case nil: return nil
    case .thisDevice: return await stayOnDevice()
    case .storage(let kind):
      guard let wiring = sync.wiring, let runtime = sync.runtime else { return nil }
      ownFailure = nil
      let model = connect ?? SyncConnectModel(purpose: .connect, runtime: runtime, wiring: wiring)
      connect = model
      await model.choose(kind)
      return nil
    }
  }

  /// The choice a finished pass made.
  func finish() async -> SyncStorageChoice? {
    guard let connect, connect.step.isFinished, case .storage(let kind) = selection else { return nil }
    await end(connect)
    return .connected(kind)
  }

  /// Gives up the connected storage, so that the cards are there again. What it holds stays there, and what came from it stays here.
  func disconnect() async {
    guard canDisconnect, let runtime = sync.runtime else { return }
    isAskingToDisconnect = false
    ownFailure = nil
    isDisconnecting = true
    defer { isDisconnecting = false }
    do throws(SyncStartupError) {
      try await runtime.detach()
      selection = nil
      if let kept = await sync.wiring?.signOutUnusedDrives() { ownFailure = words.signOutFailed(kept) }
    } catch {
      ownFailure = words.presented(error, kind: attached)
    }
    await refresh()
  }

  /// The page went away: an idle pass is cancelled, and one with work in flight finishes.
  func leave() {
    guard let connect, !connect.isWorking else { return }
    connect.cancel()
    self.connect = nil
  }

  private func stayOnDevice() async -> SyncStorageChoice? {
    ownFailure = nil
    isStaying = true
    defer { isStaying = false }
    if let connect { await end(connect) }
    guard attachesOnItsOwn, let runtime = sync.runtime else { return .thisDevice }
    do throws(SyncStartupError) {
      try await runtime.detach()
      return .thisDevice
    } catch {
      ownFailure = words.presented(error, kind: .iCloud)
      return nil
    }
  }

  private func end(_ pass: SyncConnectModel) async {
    connect = nil
    pass.cancel()
    await pass.cancelled()
  }

  private func refuse(_ reason: String) {
    readiness = .refused(reason)
    selection = .thisDevice
  }
}
