import Foundation
import Observation
import ShadowSync
import ShadowSyncRuntime

/// Every action goes through the vault's one `SyncRuntime`, which runs calls one at a time, so two windows acting at once are told what the other did.
@MainActor
@Observable
final class SyncSettingsModel {
  enum Overview: Equatable {
    case loading
    /// Sync has no runtime: no vault is open, or this device has no place for sync's files.
    case unavailable
    /// Nil when sync was never set up on this device.
    case off(SyncTurnedOffReason?)
    case attached(SyncLocation, SyncPhase?)
    /// A move or follow started here has not finished; nil when its record cannot be read.
    case moving(SyncMoveJournal?)
    case unreadable(PresentedError)
  }

  enum Confirmation: Equatable {
    case disconnect
    case abandonMove
    case stayAfterMove
  }

  enum Work: Equatable {
    case signingIn(SyncProviderKind)
    case disconnecting
    case continuingMove
    case abandoningMove
    case staying
  }

  enum Notice: Equatable {
    case disconnected
    case moveAbandoned
    case stayed
  }

  let sync: SyncRuntimes
  private(set) var overview = Overview.loading
  /// The keychain refuses this build (a Mac build signed without a team), as the runtime found; nothing can be connected, moved or followed.
  private(set) var isKeychainRefused = false
  /// The drive to sign in to again before the vault can sync or finish its move: its account is signed out, or the drive took the app's access back.
  private(set) var signInNeeded: SyncLocation?
  /// Who is signed in to the attached drive: for the screen only.
  private(set) var account: StorageAccount?
  private(set) var work: Work?
  private(set) var notice: Notice?
  var confirmation: Confirmation?
  var failure: PresentedError?
  private(set) var connect: SyncConnectModel?
  private let signInRun: SyncSignInRun?
  /// Set once another account than the location's was refused, which the browser would only offer again.
  private var signsInPrivately = false
  private var refusingDrive: SyncProviderKind?

  private var errors: SyncSettingsErrors { SyncSettingsErrors(app: sync.identity) }

  init(sync: SyncRuntimes) {
    self.sync = sync
    signInRun = sync.wiring.map { SyncSignInRun(drives: $0.drives) }
  }

  var wiring: SyncWiring? { sync.wiring }

  var canChangeLocation: Bool { work == nil && !isKeychainRefused && connect?.isWorking != true }

  /// An app that connects iCloud by itself has no "This Device Only" to choose, and its move keeps to storages.
  var offersThisDeviceOnly: Bool { wiring?.attachesICloudOnFirstUse == false }

  var attachedDrive: SyncProviderKind? {
    guard case .attached(let location, _) = overview, location.kind.needsSignIn else { return nil }
    return location.kind
  }

  /// What to do about the attached location's phase. For a drive the phase is only asked again by a sync, so its advice goes with `signInNeeded`.
  var advice: String? {
    guard case .attached(let location, let phase) = overview else { return nil }
    let text = SyncLocationText(app: sync.identity)
    guard location.kind.needsSignIn, phase == .accountUnavailable || phase == .accountChanged else { return text.advice(phase) }
    guard canSignIn(to: location) else { return text.unregisteredAdvice(location.kind) }
    return signInNeeded.map { text.signInAdvice($0.kind) }
  }

  /// False for a location another edition of the app saved, whose registration with the drive is not this build's.
  func canSignIn(to location: SyncLocation) -> Bool {
    wiring?.drives.registrations.refusal(of: location.settings) == nil
  }

  func refresh() async {
    var needed: SyncLocation?
    defer { signInNeeded = needed }
    guard let wiring, let runtime = sync.runtime else {
      overview = .unavailable
      return
    }
    let store: SyncLocationStore
    let record: SyncLocationRecord
    do throws(SyncLocationError) {
      store = try wiring.locationStore()
      record = try store.load()
    } catch {
      overview = .unreadable(errors.presented(error, kind: nil))
      return
    }
    let phase = await runtime.currentPhase
    isKeychainRefused = phase == .keychainUnavailable ? true : !(await runtime.keychainUsable())
    switch record {
    case .firstUse: overview = .off(nil)
    case .turnedOff(let reason): overview = .off(reason)
    case .attached(let location):
      account = wiring.signedInAccount(location.kind)
      do throws(SyncMoveError) {
        if let journal = try SyncMoveJournalStore(beside: store).load() {
          overview = .moving(journal)
          needed = [location, journal.target].first(where: refusesSignIn)
          return
        }
      } catch {
        overview = .moving(nil)
        return
      }
      overview = .attached(location, phase)
      if sync.status.needsAccount, location.kind.needsSignIn, canSignIn(to: location) { needed = location }
      closeOvertakenConnect()
    }
  }

  private func refusesSignIn(_ location: SyncLocation) -> Bool {
    guard location.kind.needsSignIn, let drives = wiring?.drives, canSignIn(to: location) else { return false }
    return location.kind == refusingDrive || drives.account(for: location.settings) == .noAccount
  }

  /// iCloud attaches on its own on first use, which can land while a connect pass still waits on a choice that could only be refused as already attached.
  private func closeOvertakenConnect() {
    guard let connect, connect.purpose == .connect else { return }
    switch connect.step {
    case .choosing, .signIn, .discovered: break
    case .s3Form, .confirmingMove, .working, .finished: return
    }
    connect.cancel()
    self.connect = nil
  }

  func startConnect() {
    begin(.connect)
  }

  func startMove() {
    begin(.move)
  }

  /// Follows the move named by the notice the attached vault holds: iCloud and S3 with saved keys go straight on, a folder asks to be chosen here.
  func startFollow(_ notice: VaultMoveNotice) async {
    guard let target = notice.targetLocation?.settings else {
      failure = PresentedError(
        headline: String(
          localized: "The move names a location this version of \(sync.identity.displayName) cannot read. Update \(sync.identity.displayName).", table: "SyncSettings",
          bundle: .module), detail: nil)
      return
    }
    guard let model = begin(.follow(target: target)) else { return }
    await model.begin()
  }

  /// The page went away (a sheet swiped down, the Settings window closed): an idle pass is cancelled at once, and one with work in flight finishes.
  func leave() {
    guard let connect, !connect.isWorking else { return }
    connect.cancel()
    self.connect = nil
  }

  func closeConnect() async {
    let closed = connect
    refusingDrive = closed?.refusingDrive
    closed?.cancel()
    connect = nil
    await closed?.cancelled()
    await refresh()
  }

  /// "This Device Only" among the storages to move to: that is no move but a disconnect, which asks first.
  func stayOnDeviceInstead() async {
    await closeConnect()
    confirm(.disconnect)
  }

  /// Signs in to `signInNeeded` again, as its own account and no other, then syncs, or carries on the move, at once.
  func signInAgain(through sheet: @escaping SyncSignInSheet) async {
    guard work == nil, connect == nil, let signInRun, let location = signInNeeded else { return }
    confirmation = nil
    notice = nil
    failure = nil
    work = .signingIn(location.kind)
    let signedIn: StorageAccount?
    do throws(SyncSignInError) {
      signedIn = try await signInRun.signIn(location.kind, expecting: location.account, isPrivate: signsInPrivately, through: sheet)
    } catch {
      signsInPrivately = error == .otherAccount
      failure = errors.presented(error, kind: location.kind)
      work = nil
      return
    }
    work = nil
    guard signedIn != nil else { return }
    signsInPrivately = false
    refusingDrive = nil
    signInNeeded = nil
    account = signedIn
    if case .moving = overview { return await continueMove() }
    await sync.signedInAgain()
    await refresh()
  }

  func stopSigningIn() {
    signInRun?.stop()
  }

  func confirm(_ confirmation: Confirmation) {
    guard work == nil else { return }
    notice = nil
    failure = nil
    self.confirmation = confirmation
  }

  /// Waits for a sync in flight; the vault and the synced copy, with its keys, stay where they are.
  func disconnect() async {
    await perform(.disconnecting, notice: .disconnected) { runtime throws(SyncStartupError) in try await runtime.detach() }
  }

  func continueMove() async {
    guard case .moving(let journal?) = overview else { return }
    refusingDrive = nil
    let source = wiring?.attachedKind
    await perform(.continuingMove, notice: nil) { runtime throws(SyncMoveError) in
      do throws(SyncMoveError) {
        switch journal {
        case .movingOut(_, let target): _ = try await runtime.moveVault(to: target.settings)
        case .following(_, let target): _ = try await runtime.followMove(to: target.settings)
        }
      } catch {
        refusingDrive = error.refusingDrive(source: source, target: journal.target.kind)
        throw error
      }
    }
  }

  func abandonMove() async {
    await perform(.abandoningMove, notice: .moveAbandoned) { runtime throws(SyncMoveError) in try await runtime.abandonMove() }
  }

  func stayAfterMove() async {
    await perform(.staying, notice: .stayed) { runtime throws(SyncMoveError) in try await runtime.stayAfterMove() }
  }

  @discardableResult
  private func begin(_ purpose: SyncConnectModel.Purpose) -> SyncConnectModel? {
    guard canChangeLocation, let wiring, let runtime = sync.runtime else { return nil }
    connect?.cancel()
    notice = nil
    failure = nil
    confirmation = nil
    let model = SyncConnectModel(purpose: purpose, runtime: runtime, wiring: wiring)
    connect = model
    return model
  }

  private func perform<E: Error>(_ work: Work, notice: Notice?, _ action: (SyncRuntime) async throws(E) -> Void) async {
    guard self.work == nil, let runtime = sync.runtime else { return }
    confirmation = nil
    failure = nil
    self.work = work
    defer { self.work = nil }
    do throws(E) {
      try await action(runtime)
      self.notice = notice
      if let kept = await sync.wiring?.signOutUnusedDrives() { failure = errors.signOutFailed(kept) }
    } catch {
      if SyncSettingsErrors.isKeychainRefusal(error) { isKeychainRefused = true }
      failure = errors.presented(error, kind: kind)
    }
    await refresh()
  }

  private var kind: SyncProviderKind? {
    switch overview {
    case .attached(let location, _): location.kind
    case .moving(let journal?): journal.target.kind
    default: nil
    }
  }
}
