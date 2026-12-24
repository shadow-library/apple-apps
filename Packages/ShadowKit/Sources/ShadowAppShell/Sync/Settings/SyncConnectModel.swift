import Foundation
import Observation
import ShadowSync
import ShadowSyncRuntime
import ShadowSyncS3

/// One pass through choosing a storage: turning sync on (with an explicit create or join, except on iCloud), moving the vault to another storage, or
/// following a move another device made. Nothing is attached, moved or followed until the last step, and cancelling puts back any S3 keys it saved and signs
/// out of any drive the vault does not use.
@MainActor
@Observable
final class SyncConnectModel {
  enum Purpose: Equatable {
    case connect
    case move
    /// `target` is the new location as the notice names it, without this device's folder access or keys.
    case follow(target: SyncProviderSettings)
  }

  enum Work: Equatable {
    case checking
    case signingIn(SyncProviderKind)
    case attaching
    case moving
    case following
  }

  enum Finish: Equatable {
    case attached(SyncPhase)
    case moved(SyncLocation)
    case superseded(VaultMoveNotice)
  }

  enum Step: Equatable {
    case choosing
    case s3Form
    /// The settings name a drive to sign in to, or to go on with as whoever is signed in already.
    case signIn(SyncProviderSettings)
    case discovered(SyncProviderSettings, VaultDiscovery)
    case confirmingMove(SyncProviderSettings)
    case working(Work)
    case finished(Finish)
  }

  private struct SavedKeys {
    let settings: SyncS3Settings
    let previous: S3Credentials?
  }

  let purpose: Purpose
  let options: [SyncProviderOption]
  private(set) var step = Step.choosing
  var s3 = SyncS3Form()
  private(set) var s3Issue: SyncS3Form.Issue?
  /// The S3 storage answered that it does not honour conditional writes; two devices setting up at the same moment could then both win.
  private(set) var conditionalWritesUnsupported = false
  /// Who is signed in to the drive this pass has got to: for the screen only.
  private(set) var account: StorageAccount?
  /// The drive that turned its saved sign-in away while a move or follow ran, which no phase says.
  private(set) var refusingDrive: SyncProviderKind?
  var isImporterPresented = false
  var failure: PresentedError?

  private let runtime: SyncRuntime
  private let wiring: SyncWiring
  /// Every S3 keychain item this pass wrote, by item name, with what it held before the first write.
  private var savedKeys: [String: SavedKeys] = [:]
  private let signInRun: SyncSignInRun
  /// Set once another account than the location's was refused, which the browser would only offer again.
  private var signsInPrivately = false
  private var signingOut: Task<Void, Never>?
  private var stopLooking: (() -> Void)?

  private var errors: SyncSettingsErrors { SyncSettingsErrors(app: wiring.identity) }

  init(purpose: Purpose, runtime: SyncRuntime, wiring: SyncWiring) {
    self.purpose = purpose
    self.runtime = runtime
    self.wiring = wiring
    signInRun = SyncSignInRun(drives: wiring.drives)
    options = SyncProviderOption.all(hasICloud: wiring.cloudKit != nil, registrations: wiring.drives.registrations, movingFrom: purpose == .move ? wiring.attachedKind : nil)
  }

  var isWorking: Bool {
    guard case .working = step else { return false }
    return true
  }

  /// For a follow: goes straight to what the notice's storage needs on this device.
  func begin() async {
    guard case .follow(let target) = purpose else { return }
    switch target {
    case .iCloud(let settings):
      guard wiring.cloudKit?.settings == settings else {
        failure = PresentedError(headline: SyncProviderOption(kind: .iCloud, unavailability: .notSignedForICloud).reason(app: wiring.identity) ?? "", detail: nil)
        return
      }
      await check(target)
    case .localFolder:
      isImporterPresented = true
    case .s3(let settings):
      let stored: S3Credentials?
      do throws(SyncCredentialError) {
        stored = try wiring.stores.s3Credentials.load(for: settings)
      } catch {
        stored = nil
      }
      s3 = SyncS3Form(settings)
      if stored == nil {
        step = .s3Form
      } else {
        await check(target)
      }
    case .oneDrive, .googleDrive: await followDrive(target)
    }
  }

  /// The notice's folder is reached under this build's own registration, never with the client id or the redirect address another device wrote into it.
  private func followDrive(_ target: SyncProviderSettings) async {
    guard let settings = wiring.driveSettings(following: target) else {
      let isRegistered = wiring.drives.registrations.kinds.contains(target.kind)
      let missing = SyncProviderOption(kind: target.kind, unavailability: .noAppRegistration).reason(app: wiring.identity) ?? ""
      failure = PresentedError(headline: isRegistered ? SyncLocationText(app: wiring.identity).unregisteredAdvice(target.kind) : missing, detail: nil)
      return
    }
    askToSignIn(settings)
    if account != nil { await check(settings) }
  }

  func choose(_ kind: SyncProviderKind) async {
    guard !isWorking, options.first(where: { $0.kind == kind })?.isAvailable == true else { return }
    failure = nil
    switch kind {
    case .iCloud:
      guard let cloudKit = wiring.cloudKit else { return }
      await check(.iCloud(cloudKit.settings))
    case .localFolder:
      isImporterPresented = true
    case .s3:
      s3Issue = nil
      step = .s3Form
    case .oneDrive, .googleDrive:
      guard let settings = wiring.driveSettings(kind) else { return }
      askToSignIn(settings)
    }
  }

  /// Shows the drive's sign-in page through `sheet`, then looks at the storage. Closing the page or giving up leaves the step as it was. `asAnother` keeps the
  /// accounts the browser is signed in to out of the page.
  func signIn(asAnother: Bool = false, through sheet: @escaping SyncSignInSheet) async {
    guard case .signIn(let settings) = step else { return }
    failure = nil
    step = .working(.signingIn(settings.kind))
    let locations = try? wiring.locationStore()
    let signedIn: StorageAccount?
    do throws(SyncSignInError) {
      signedIn = try await signInRun.signIn(
        settings.kind, expecting: locations.flatMap { wiring.drives.accountInUse(settings.kind, locations: $0) }, isPrivate: asAnother || signsInPrivately, through: sheet)
    } catch {
      signsInPrivately = error == .otherAccount
      askToSignIn(settings)
      failure = errors.presented(error, kind: settings.kind)
      return
    }
    askToSignIn(settings)
    if signedIn != nil { await check(settings) }
  }

  func stopSigningIn() {
    signInRun.stop()
  }

  /// Goes on with the account signed in already.
  func continueSignedIn() async {
    guard case .signIn(let settings) = step, account != nil else { return }
    await check(settings)
  }

  private func askToSignIn(_ settings: SyncProviderSettings) {
    account = wiring.signedInAccount(settings.kind)
    step = .signIn(settings)
  }

  /// Back to where the storage was named, after it could not be used.
  private func ask(again settings: SyncProviderSettings) {
    switch settings.kind {
    case .s3: step = .s3Form
    case .oneDrive, .googleDrive: askToSignIn(settings)
    case .iCloud, .localFolder: step = .choosing
    }
  }

  func folderPicked(_ result: Result<URL, any Error>) async {
    switch result {
    case .failure(let error):
      failure = errors.presented(StorageError.unavailable(error.localizedDescription), kind: .localFolder)
    case .success(let url):
      guard !holdsAppData(url) else {
        failure = PresentedError(
          headline: String(localized: "Choose a folder outside \(wiring.identity.displayName)’s own data.", table: "SyncSettings", bundle: .module), detail: nil)
        return
      }
      do throws(StorageError) {
        await check(.localFolder(try LocalFolderAccess.settings(forPicked: url)))
      } catch {
        failure = errors.presented(error, kind: .localFolder)
      }
    }
  }

  func s3Edited() {
    s3Issue = nil
  }

  /// Probes the storage with the typed keys before saving anything, so wrong keys or an unreachable endpoint leave the keychain as it was.
  func submitS3() async {
    guard !isWorking else { return }
    failure = nil
    let validated: SyncS3Form.Validated
    switch s3.validate() {
    case .failure(let issue):
      s3Issue = issue
      return
    case .success(let value):
      validated = value
    }
    s3Issue = nil
    let provider = wiring.s3Provider(validated.configuration, credentials: validated.credentials)
    let supported: Bool
    switch await checking({ () async throws(StorageError) in try await provider.probeConditionalWrites() }) {
    case nil: return
    case .success(let value): supported = value
    case .failure(let error):
      step = .s3Form
      failure = errors.presented(error, kind: .s3)
      return
    }
    conditionalWritesUnsupported = !supported
    let settings = SyncS3Settings(validated.configuration.withConditionalWrites(supported))
    do throws(SyncCredentialError) {
      try saveKeys(validated.credentials, for: settings)
    } catch {
      step = .s3Form
      failure = errors.presented(error, kind: .s3)
      return
    }
    await check(.s3(settings))
  }

  func attach(_ choice: VaultChoice) async {
    guard case .discovered(let settings, _) = step else { return }
    await attach(settings, choice: choice)
  }

  func move() async {
    guard case .confirmingMove(let settings) = step else { return }
    failure = nil
    step = .working(.moving)
    do throws(SyncMoveError) {
      finish(try await runtime.moveVault(to: settings))
    } catch {
      step = .confirmingMove(settings)
      refusingDrive = error.refusingDrive(source: wiring.attachedKind, target: settings.kind)
      failure = errors.presented(error, kind: settings.kind)
    }
  }

  /// To the choice of a storage, also from a look into one that does not answer.
  func back() {
    if step == .working(.checking) { stopLooking?() } else if isWorking { return }
    failure = nil
    s3Issue = nil
    step = .choosing
  }

  /// Puts back every S3 item this pass saved, unless the attached location or a move in progress now names it, and signs out of the drives neither uses.
  func cancel() {
    defer { savedKeys = [:] }
    signInRun.stop()
    signingOut = Task { [wiring] in await wiring.signOutUnusedDrives() }
    let named = namedKeyItems()
    for (item, saved) in savedKeys where !named.contains(item) {
      do throws(SyncCredentialError) {
        if let previous = saved.previous {
          try wiring.stores.s3Credentials.save(previous, for: saved.settings)
        } else {
          try wiring.stores.s3Credentials.remove(for: saved.settings)
        }
      } catch {
        failure = errors.presented(error, kind: .s3)
      }
    }
  }

  /// Returns once `cancel()` has signed out.
  func cancelled() async {
    await signingOut?.value
  }

  private func check(_ storage: SyncProviderSettings) async {
    failure = nil
    if case .follow = purpose {
      await follow(storage)
      return
    }
    let (settings, discovery): (SyncProviderSettings, VaultDiscovery)
    switch await checking({ () async throws(SyncStartupError) in try await self.look(in: storage) }) {
    case nil: return
    case .success(let found): (settings, discovery) = found
    case .failure(let error):
      ask(again: storage)
      failure = errors.presented(error, kind: storage.kind)
      return
    }
    switch (purpose, discovery, settings.kind) {
    case (.move, .empty, _): step = .confirmingMove(settings)
    case (.move, _, _):
      ask(again: settings)
      failure = errors.presented(SyncMoveError.targetHoldsVault, kind: settings.kind)
    case (_, .empty, .iCloud): await attach(settings, choice: .create)
    case (_, .found(let vault), .iCloud): await attach(settings, choice: .join(vault))
    default: step = .discovered(settings, discovery)
    }
  }

  /// What a look into a storage found. Nil once the owner went back instead of waiting for it.
  private func checking<Value: Sendable, Failure: Error>(_ look: @escaping @MainActor () async throws(Failure) -> Value) async -> Result<Value, Failure>? {
    step = .working(.checking)
    let looking = Task { () async -> Result<Value, Failure> in
      do throws(Failure) { return .success(try await look()) } catch { return .failure(error) }
    }
    stopLooking = { looking.cancel() }
    let result = await looking.value
    guard !looking.isCancelled else { return nil }
    stopLooking = nil
    return result
  }

  /// Which place of the storage to use, and what it holds. What the vault left behind stays there, the copy of a move given up too, so a move passes over that to the first empty
  /// place, and a device new to the storage takes the last place with a vault. A move never settles beside another vault.
  private func look(in storage: SyncProviderSettings) async throws(SyncStartupError) -> (SyncProviderSettings, VaultDiscovery) {
    let own = wiring.attachedLocation.map { VaultDiscovery.found($0.vault) }
    var used: (SyncProviderSettings, VaultDiscovery)?
    for place in wiring.places(in: storage) {
      let discovery = try await runtime.discover(place)
      let isLeftBehind = discovery == own || discovery == .unrecognized
      if purpose == .move, !isLeftBehind { return (place, discovery) }
      if discovery == .empty { return used ?? (place, discovery) }
      if used == nil || discovery != .unrecognized { used = (place, discovery) }
    }
    return used ?? (storage, .unrecognized)
  }

  private func attach(_ settings: SyncProviderSettings, choice: VaultChoice) async {
    failure = nil
    step = .working(.attaching)
    do throws(SyncStartupError) {
      step = .finished(.attached(try await runtime.attach(settings, choice: choice)))
    } catch {
      failure = errors.presented(error, kind: settings.kind)
      switch error {
      case .setup(.vaultMismatch), .setup(.vaultNotFound): await check(settings)
      case .noStorageAccount where settings.kind.needsSignIn, .setup(.storage(.unauthenticated)) where settings.kind.needsSignIn: askToSignIn(settings)
      default: step = settings.kind == .iCloud ? .choosing : .discovered(settings, Self.discovery(for: choice))
      }
    }
  }

  private func follow(_ settings: SyncProviderSettings) async {
    step = .working(.following)
    do throws(SyncMoveError) {
      finish(try await runtime.followMove(to: settings))
    } catch {
      ask(again: settings)
      refusingDrive = error.refusingDrive(source: wiring.attachedKind, target: settings.kind)
      failure = errors.presented(error, kind: settings.kind)
    }
  }

  private func finish(_ outcome: SyncMoveOutcome) {
    switch outcome {
    case .moved(_, let location): step = .finished(.moved(location))
    case .superseded(let notice): step = .finished(.superseded(notice))
    }
  }

  private func saveKeys(_ credentials: S3Credentials, for settings: SyncS3Settings) throws(SyncCredentialError) {
    let store = wiring.stores.s3Credentials
    let previous: S3Credentials?
    do {
      previous = try store.load(for: settings)
    } catch {
      guard error == .unreadable else { throw error }
      previous = nil
    }
    let item = S3CredentialStore.itemName(for: settings)
    if savedKeys[item] == nil { savedKeys[item] = SavedKeys(settings: settings, previous: previous) }
    try store.save(credentials, for: settings)
  }

  /// The S3 items the attached location and a move in progress use; when either cannot be read, every item this pass saved counts as used.
  private func namedKeyItems() -> Set<String> {
    guard let used = (try? wiring.locationStore())?.settingsInUse() else { return Set(savedKeys.keys) }
    return Set(
      used.compactMap { settings in
        guard case .s3(let settings) = settings else { return nil }
        return S3CredentialStore.itemName(for: settings)
      })
  }

  /// The app's own files (the vault, the location file, CloudKit's index) must never sit in a sync folder, nor a sync folder in them.
  private func holdsAppData(_ url: URL) -> Bool {
    let picked = url.standardizedFileURL.resolvingSymlinksInPath().pathComponents
    let own = wiring.paths.location.deletingLastPathComponent().deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath().pathComponents
    return picked.starts(with: own) || own.starts(with: picked)
  }

  private static func discovery(for choice: VaultChoice) -> VaultDiscovery {
    switch choice {
    case .create: .empty
    case .join(let vault): .found(vault)
    }
  }
}

extension SyncMoveError {
  /// The end of the move that turned its sign-in away, when that is a drive.
  func refusingDrive(source: SyncProviderKind?, target: SyncProviderKind) -> SyncProviderKind? {
    let refusing: SyncProviderKind? =
      switch self {
      case .target(.unauthenticated): target
      case .source(.unauthenticated), .sync(.storage(.unauthenticated)), .startup(.unavailable(.accountUnavailable)): source
      default: nil
      }
    return refusing?.needsSignIn == true ? refusing : nil
  }
}
