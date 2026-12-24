import Foundation
import ShadowKeychain
import ShadowNetworking
import ShadowSync
import ShadowSyncRuntime
import ShadowTestSupport
import Testing

@testable import ShadowAppShell

@MainActor
@Suite("Sync settings with OneDrive and Google Drive", TestTimeLimit.standard)
struct SyncDriveSettingsTests {
  private static var errors: SyncSettingsErrors { SyncSettingsErrors(app: .fixture) }

  @Test func shouldOfferEachDriveOnlyToABuildRegisteredWithIt() {
    let both = SyncProviderOption.all(hasICloud: false, registrations: DriveFixture.registrations())
    let one = SyncProviderOption.all(hasICloud: false, registrations: DriveFixture.registrations(googleDrive: nil))
    let moving = SyncProviderOption.all(hasICloud: false, registrations: DriveFixture.registrations(), movingFrom: .oneDrive)

    #expect(both.filter(\.isAvailable).map(\.kind) == [.localFolder, .s3, .oneDrive, .googleDrive])
    #expect(one.first { $0.kind == .oneDrive }?.isAvailable == true)
    #expect(one.first { $0.kind == .googleDrive }?.unavailability == .noAppRegistration)
    #expect(moving.first { $0.kind == .oneDrive }?.reason(app: .fixture) == "Your library already syncs with OneDrive.")
    #expect(moving.first { $0.kind == .googleDrive }?.isAvailable == true)
  }

  @Test func shouldReadTheRegistrationsOfABuildAndAttachNothingOnItsOwnWhenTheOwnerChooses() throws {
    let markers: [String: Any] = ["CloudKitContainer": "iCloud.com.shadow.apps.shelltest", "PushNotifications": true]
    let capabilities = SyncCapabilities(infoDictionary: [SyncCapabilities.infoPlistKey: markers])
    let bundle = "com.shadow.apps.shelltest.tests"

    let choosing = try SyncWiring.live(
      identity: .fixture, attachesICloudOnFirstUse: false, capabilities: capabilities, info: DriveFixture.info(), bundleIdentifier: bundle)
    let shipped = try SyncWiring.live(identity: .fixture, capabilities: capabilities, info: [:], bundleIdentifier: bundle)

    #expect(choosing.drives.registrations == DriveFixture.registrations())
    #expect(choosing.cloudKit != nil)
    #expect(try choosing.environment().automatic == nil)
    #expect(shipped.drives.registrations == .none)
    #expect(try shipped.environment().automatic != nil)
    #expect(AppIdentity.fixture.oneDriveCallback.absoluteString == "com.shadow.apps.shelltest://onedrive-sign-in")
  }

  @Test func shouldStayDetachedInABuildWithICloudUntilTheOwnerConnectsIt() async throws {
    let clients = CloudKitClients()
    clients.zone.signIn("user-one", notify: false)
    let device = try await SettingsDevice.launch(try SyncWorld(cloudKit: clients.access(), attachesICloudOnFirstUse: false))
    try await Task.sleep(for: .milliseconds(200))
    #expect(try device.location() == .firstUse)
    #expect(clients.count == 0)

    device.model.startConnect()
    let connect = try #require(device.model.connect)
    await connect.choose(.iCloud)

    #expect(connect.step.isFinished, "\(connect.step), \(String(describing: connect.failure))")
    await device.model.closeConnect()
    guard case .attached(let location, _) = device.model.overview else {
      Issue.record("iCloud is not attached: \(device.model.overview)")
      return
    }
    #expect(location.kind == .iCloud)
    await device.shutDown()
  }

  @Test(arguments: DriveFixture.drives)
  func shouldSignInThenCreateTheVaultInTheDrivesOwnFolder(_ kind: SyncProviderKind) async throws {
    let device = try await DriveDevice.launch()
    device.model.startConnect()
    let connect = try #require(device.model.connect)

    await connect.choose(kind)
    guard case .signIn(let settings) = connect.step else {
      Issue.record("no sign-in was asked for: \(connect.step)")
      return
    }
    #expect(settings.kind == kind && connect.account == nil)
    await connect.signIn(through: device.pages.signing(in: "ada"))

    #expect(connect.step == .discovered(settings, .empty))
    #expect(connect.account?.label == DriveFixture.label(kind, "ada"))
    #expect(device.pages.shown.map(\.isPrivate) == [false])
    #expect(try device.settings.location() == .firstUse)
    await connect.attach(.create)
    await device.model.closeConnect()

    let location = try device.attached()
    #expect(location.settings == settings && location.account == DriveFixture.binding(kind, "ada"))
    #expect(SettingsFolders.holdsVault(device.files.folder(kind, of: "ada")))
    #expect(try device.isSignedIn(to: kind))
    #expect(device.model.account?.label == DriveFixture.label(kind, "ada"))
    #expect(device.model.signInNeeded == nil && device.model.advice == nil)
    try await device.writeUploaded("Ashfall")
    await device.shutDown()
  }

  @Test func shouldJoinTheVaultAnotherDeviceMadeWithTheSameAccount() async throws {
    let keychain = InMemoryKeychain()
    let first = try await DriveDevice.launch(keychain: keychain.device("mac"))
    try await first.connect(.googleDrive, as: "ada") { _ in .create }
    let vault = try first.attached().vault
    keychain.deliver()
    let second = try await DriveDevice.launch(server: first.server, files: first.files, keychain: keychain.device("phone"))

    try await second.connect(.googleDrive, as: "ada") { discovery in
      #expect(discovery == .found(vault))
      return .join(vault)
    }

    #expect(try second.attached().vault == vault)
    await second.settings.shutDown()
    await first.shutDown()
  }

  @Test(arguments: DriveFixture.drives)
  func shouldSaveNothingAndSayWhyWhenASignInDoesNotSucceed(_ kind: SyncProviderKind) async throws {
    let device = try await DriveDevice.launch()
    device.model.startConnect()
    let connect = try #require(device.model.connect)
    await connect.choose(kind)
    let asked = connect.step
    let name = SyncProviderOption.name(of: kind)

    await connect.signIn(through: device.pages.failing(.closed))
    #expect(connect.step == asked && connect.failure == nil)

    await connect.signIn(through: device.pages.answering("error=access_denied"))
    #expect(connect.step == asked)
    #expect(connect.failure?.headline == "Shell Test was not allowed to use its folder in \(name). Sign in again and allow it, or choose other storage.")

    await connect.signIn(through: device.pages.failing(.offline(URLError(.notConnectedToInternet))))
    #expect(connect.failure?.headline == Self.errors.presented(StorageError.unavailable(""), kind: kind).headline)

    var stale: URL?
    await connect.signIn(
      through: device.pages.sheet { page in
        stale = try FakeSignIn.callback(for: page.url, owner: "eve")
        throw SyncSignInSheetError.closed
      })
    let other = try #require(stale)
    await connect.signIn(through: device.pages.sheet { _ in other })
    #expect(connect.failure?.headline == "The sign-in to \(name) did not finish, and nothing was saved. Try again.")
    #expect(connect.failure?.detail == "oauth.state_mismatch")

    await connect.signIn(through: device.pages.failing(.unavailable))
    #expect(connect.failure?.headline == "The sign-in to \(name) did not finish, and nothing was saved. Try again.")

    #expect(try device.world.wiring.stores.tokens.allKeys().isEmpty)
    #expect(connect.step == asked && connect.account == nil)
    connect.back()
    #expect(connect.step == .choosing && connect.failure == nil)
    await device.shutDown()
  }

  @Test func shouldStopWaitingForAPageTheOwnerLeftOpen() async throws {
    let device = try await DriveDevice.launch()
    device.model.startConnect()
    let connect = try #require(device.model.connect)
    await connect.choose(.oneDrive)
    let asked = connect.step
    let (opened, isOpen) = AsyncStream.makeStream(of: Void.self)

    let signIn = Task {
      await connect.signIn(
        through: device.pages.sheet { page in
          isOpen.yield()
          try? await Task.sleep(for: .seconds(600))
          return try FakeSignIn.callback(for: page.url, owner: "ada")
        })
    }
    for await _ in opened { break }
    #expect(connect.step == .working(.signingIn(.oneDrive)))
    connect.stopSigningIn()
    await signIn.value

    #expect(connect.step == asked && connect.failure == nil)
    #expect(try !device.isSignedIn(to: .oneDrive))
    await device.shutDown()
  }

  @Test(arguments: DriveFixture.drives)
  func shouldForgetTheAccountOfAPassThatIsGivenUp(_ kind: SyncProviderKind) async throws {
    let device = try await DriveDevice.launch()
    let connect = try await device.signIn(to: kind, as: "ada")
    #expect(try device.isSignedIn(to: kind))

    connect.back()
    await connect.choose(kind)
    #expect(connect.account?.label == DriveFixture.label(kind, "ada"), "going back keeps the sign-in while the pass is open")
    await connect.continueSignedIn()
    guard case .discovered = connect.step else {
      Issue.record("going on as the same account did not look at the drive: \(connect.step)")
      return
    }
    connect.back()
    await connect.choose(kind)
    await connect.signIn(asAnother: true, through: device.pages.signing(in: "bob"))
    #expect(device.pages.shown.map(\.isPrivate) == [false, true])
    #expect(connect.account?.label == DriveFixture.label(kind, "bob"))

    await device.model.closeConnect()

    #expect(try !device.isSignedIn(to: kind))
    #expect(try device.world.wiring.stores.tokens.allKeys().isEmpty)
    #expect(try device.settings.location() == .firstUse)
    #expect(!SettingsFolders.holdsVault(device.files.folder(kind, of: "ada")))
    await device.shutDown()
  }

  @Test func shouldForgetTheDriveOfAPassThatEndsInAnotherStorage() async throws {
    let device = try await DriveDevice.launch()
    let connect = try await device.signIn(to: .oneDrive, as: "ada")
    connect.back()

    await connect.folderPicked(.success(device.world.folder))
    await connect.attach(.create)
    #expect(connect.step.isFinished)
    await device.model.closeConnect()

    #expect(try !device.isSignedIn(to: .oneDrive))
    #expect(try device.attached().kind == .localFolder)
    await device.shutDown()
  }

  @Test(arguments: DriveFixture.drives)
  func shouldSignInAgainAsTheSameAccountOnlyAndSyncAtOnce(_ kind: SyncProviderKind) async throws {
    let device = try await DriveDevice.launch()
    try await device.connect(kind, as: "ada") { _ in .create }
    #expect(device.settings.sync.driveToSignInTo() == nil)

    device.files.refuse(.everything)
    try await ShellStore.writeNote("Ashfall", in: device.settings.store)
    try await SyncWorld.until("the drive refuses the saved sign-in") { device.settings.sync.status == .attentionNeeded(.accountUnavailable) }
    await device.model.refresh()
    #expect(device.model.signInNeeded?.kind == kind)
    #expect(device.settings.sync.driveToSignInTo() == kind)
    let name = SyncProviderOption.name(of: kind)
    #expect(device.model.advice == "Sign in again with the \(name) account your library syncs with. Your changes are kept on this device until then.")

    await device.model.signInAgain(through: device.pages.signing(in: "bob"))
    #expect(device.model.failure?.headline == Self.errors.presented(SyncSignInError.otherAccount, kind: kind).headline)
    #expect(device.model.failure?.headline.hasPrefix("That is not the \(name) account your library syncs with") == true)
    #expect(try device.drives.signedInAccount(kind)?.label == DriveFixture.label(kind, "ada"), "the other account never replaces it")
    await device.model.signInAgain(through: device.pages.failing(.closed))
    #expect(device.model.failure == nil && device.model.signInNeeded != nil && device.model.work == nil)

    device.files.refuse(.nothing)
    await device.model.signInAgain(through: device.pages.signing(in: "ada"))

    #expect(device.pages.shown.suffix(3).map(\.isPrivate) == [false, true, true], "the browser would offer the refused account again")
    #expect(device.model.failure == nil && device.model.signInNeeded == nil && device.model.advice == nil)
    try await SyncWorld.until("the note goes up without waiting for the next poll") { try await SyncWorld.isUploaded(device.settings.store) }
    #expect(device.settings.sync.driveToSignInTo() == nil)
    await device.shutDown()
  }

  @Test(arguments: DriveFixture.drives)
  func shouldLaunchOfflineAsTheSignedInAccountWithoutARequest(_ kind: SyncProviderKind) async throws {
    let keychain = InMemoryKeychain().device("mac")
    let stored = try SyncWorld.openStore()
    let device = try await DriveDevice.launch(keychain: keychain, stored: stored)
    try await device.connect(kind, as: "ada") { _ in .create }
    await device.settings.sync.shutDown()
    device.server.fail(with: .notConnectedToInternet)
    let asked = device.server.requests.count

    let relaunched = try await DriveDevice.launch(server: device.server, files: device.files, keychain: keychain, directory: device.world.directory, stored: stored)

    #expect(await relaunched.world.wiring.account(for: try relaunched.attached().settings) == .available(DriveFixture.binding(kind, "ada")))
    #expect(try await relaunched.settings.runtime.currentPhase?.canSync == true)
    #expect(relaunched.model.signInNeeded == nil)
    #expect(relaunched.model.account?.label == DriveFixture.label(kind, "ada"))
    #expect(device.server.requests.count == asked)
    await relaunched.shutDown()
  }

  @Test func shouldAskForASignInWhenThisDeviceHasNoneForItsLocation() async throws {
    let keychain = InMemoryKeychain().device("mac")
    let stored = try SyncWorld.openStore()
    let device = try await DriveDevice.launch(keychain: keychain, stored: stored)
    try await device.connect(.oneDrive, as: "ada") { _ in .create }
    await device.settings.sync.shutDown()
    for key in try device.world.wiring.stores.tokens.allKeys() { try device.world.wiring.stores.tokens.removeValue(forKey: key) }

    let relaunched = try await DriveDevice.launch(server: device.server, files: device.files, keychain: keychain, directory: device.world.directory, stored: stored)
    try await SyncWorld.until("sync says the account is gone") { relaunched.settings.sync.status == .attentionNeeded(.accountUnavailable) }
    await relaunched.model.refresh()
    #expect(relaunched.model.signInNeeded?.kind == .oneDrive)

    await relaunched.model.signInAgain(through: relaunched.pages.signing(in: "ada"))

    #expect(relaunched.model.failure == nil && relaunched.model.signInNeeded == nil)
    #expect(try await relaunched.settings.runtime.currentPhase?.canSync == true)
    await relaunched.shutDown()
  }

  @Test func shouldForgetAtLaunchASignInThatNothingUses() async throws {
    let keychain = InMemoryKeychain().device("mac")
    let device = try await DriveDevice.launch(keychain: keychain)
    _ = try await device.signIn(to: .googleDrive, as: "ada")
    await device.settings.sync.shutDown()
    #expect(try device.isSignedIn(to: .googleDrive), "the app was stopped with the pass open")

    let relaunched = try await DriveDevice.launch(server: device.server, files: device.files, keychain: keychain, directory: device.world.directory)

    #expect(try !relaunched.isSignedIn(to: .googleDrive))
    await relaunched.shutDown()
  }

  @Test(arguments: DriveFixture.drives)
  func shouldSignOutWhenDisconnectingAndLeaveTheSyncedCopy(_ kind: SyncProviderKind) async throws {
    let device = try await DriveDevice.launch()
    try await device.connect(kind, as: "ada") { _ in .create }
    #expect(device.model.attachedDrive == kind)

    device.model.confirm(.disconnect)
    await device.model.disconnect()

    #expect(device.model.overview == .off(.disconnected) && device.model.notice == .disconnected && device.model.failure == nil)
    #expect(try !device.isSignedIn(to: kind))
    #expect(SettingsFolders.holdsVault(device.files.folder(kind, of: "ada")))
    await device.shutDown()
  }

  @Test(arguments: [(SyncProviderKind.oneDrive, SyncProviderKind.googleDrive), (.googleDrive, .oneDrive)])
  func shouldMoveFromOneDriveToTheOtherAndSignOutOfTheOld(from source: SyncProviderKind, to target: SyncProviderKind) async throws {
    let device = try await DriveDevice.launch()
    try await device.connect(source, as: "ada") { _ in .create }
    try await device.writeUploaded("Ashfall")
    let vault = try device.attached().vault
    try await SyncWorld.until("the vault is idle") { device.settings.sync.status == .upToDate }
    await device.model.refresh()

    device.model.startMove()
    let connect = try await device.signIn(to: target, as: "bob")
    guard case .confirmingMove(let settings) = connect.step else {
      Issue.record("the empty drive was not offered for the move: \(connect.step), \(String(describing: connect.failure))")
      return
    }
    #expect(connect.options.first { $0.kind == source }?.unavailability == .inUse)
    #expect(settings.kind == target)
    await connect.move()
    #expect(connect.step.isFinished, "\(connect.step), \(String(describing: connect.failure))")
    await device.model.closeConnect()

    let location = try device.attached()
    #expect(location.kind == target && location.vault == vault && location.account == DriveFixture.binding(target, "bob"))
    #expect(SettingsFolders.holdsVault(device.files.folder(target, of: "bob")))
    #expect(try device.isSignedIn(to: target) && !device.isSignedIn(to: source))
    try await device.writeUploaded("Emberwake")
    await device.shutDown()
  }

  @Test func shouldMoveToADriveBesideWhatWasLeftThere() async throws {
    let keychain = InMemoryKeychain()
    let device = try await DriveDevice.launch(keychain: keychain.device("mac"))
    _ = try await device.settings.connect(device.world.folder) { _ in .create }
    try await device.writeUploaded("Ashfall")
    let vault = try device.attached().vault

    try await device.move(to: .googleDrive, as: "ada", givingUp: true)
    #expect(try device.attached().kind == .localFolder)
    #expect(SettingsFolders.holdsVault(device.files.folder(.googleDrive, of: "ada")))
    try await device.move(to: .googleDrive, as: "ada")
    #expect(try DriveFixture.folder(of: device.attached().settings) == "Sync 2")
    try await device.move(to: .oneDrive, as: "ada")
    #expect(try DriveFixture.folder(of: device.attached().settings) == "Sync")
    try await device.move(to: .googleDrive, as: "ada")

    let location = try device.attached()
    #expect(location.kind == .googleDrive && location.vault == vault && DriveFixture.folder(of: location.settings) == "Sync 3")
    #expect(SettingsFolders.holdsVault(device.files.folder(.googleDrive, of: "ada", named: "Sync 3")))
    try await device.writeUploaded("Emberwake")

    keychain.deliver()
    let other = try await DriveDevice.launch(server: device.server, files: device.files, keychain: keychain.device("phone"))
    let connect = try await other.signIn(to: .googleDrive, as: "ada")
    #expect(connect.step == .discovered(location.settings, .found(vault)))
    await other.settings.shutDown()
    await device.shutDown()
  }

  @Test func shouldNotMoveBesideAnotherVaultOnADrive() async throws {
    let first = try await DriveDevice.launch()
    try await first.connect(.googleDrive, as: "ada") { _ in .create }
    let second = try await DriveDevice.launch(server: first.server, files: first.files)
    try await second.connect(.oneDrive, as: "ada") { _ in .create }

    second.model.startMove()
    let connect = try await second.signIn(to: .googleDrive, as: "ada")

    #expect(connect.failure?.headline == Self.errors.presented(SyncMoveError.targetHoldsVault, kind: .googleDrive).headline)
    #expect(connect.step == .signIn(try first.attached().settings))
    await second.settings.shutDown()
    await first.shutDown()
  }

  @Test func shouldKeepTheDriveItSyncsWithWhenAMoveIsGivenUp() async throws {
    let device = try await DriveDevice.launch()
    try await device.connect(.oneDrive, as: "ada") { _ in .create }
    #expect(device.model.offersThisDeviceOnly)
    device.model.startMove()
    _ = try await device.signIn(to: .googleDrive, as: "ada")

    await device.model.stayOnDeviceInstead()

    #expect(device.model.connect == nil && device.model.confirmation == .disconnect)
    #expect(try device.isSignedIn(to: .oneDrive) && !device.isSignedIn(to: .googleDrive))
    #expect(try device.attached().kind == .oneDrive)
    await device.shutDown()
  }

  @Test func shouldFollowAMoveIntoADriveOnceSignedInAsItsAccount() async throws {
    let (mover, follower) = try await Self.movedToOneDrive()
    guard case .attached(_, .vaultMoved(let notice)?) = follower.model.overview else {
      Issue.record("the follower was not told of the move: \(follower.model.overview)")
      return
    }

    await follower.model.startFollow(notice)
    let connect = try #require(follower.model.connect)
    guard case .signIn(let settings) = connect.step else {
      Issue.record("the follower was not asked to sign in: \(connect.step), \(String(describing: connect.failure))")
      return
    }
    #expect(settings == (try mover.attached()).settings)
    await connect.signIn(through: follower.pages.signing(in: "eve"))
    #expect(connect.failure?.headline == Self.errors.presented(SyncMoveError.targetMissingVault, kind: .oneDrive).headline)
    #expect(connect.step == .signIn(settings) && connect.account?.label == "eve")

    await connect.signIn(asAnother: true, through: follower.pages.signing(in: "ada"))

    #expect(connect.step.isFinished, "\(connect.step), \(String(describing: connect.failure))")
    await follower.model.closeConnect()
    let location = try follower.attached()
    #expect(location.kind == .oneDrive && location.account == DriveFixture.binding(.oneDrive, "ada"))
    #expect(try follower.isSignedIn(to: .oneDrive))
    await follower.settings.shutDown()
    await mover.shutDown()
  }

  @Test(arguments: [nil, "7c9e6679-7425-40de-944b-e07fc1f90ae7"])
  func shouldSayWhyItCannotFollowAMoveIntoADriveOfAnotherRegistration(clientID: String?) async throws {
    let (mover, follower) = try await Self.movedToOneDrive(followerClientID: clientID)
    guard case .attached(_, .vaultMoved(let notice)?) = follower.model.overview else {
      Issue.record("the follower was not told of the move: \(follower.model.overview)")
      return
    }

    await follower.model.startFollow(notice)

    let connect = try #require(follower.model.connect)
    #expect(connect.step == .choosing)
    let expected =
      clientID == nil
      ? "OneDrive sync is not available in Shell Test yet."
      : "This copy of Shell Test cannot use the OneDrive folder your library is in. Another edition of the app made it."
    #expect(connect.failure?.headline == expected)
    await follower.settings.shutDown()
    await mover.shutDown()
  }

  @Test func shouldSignInAgainInTheMiddleOfAMoveAndGoOnWithIt() async throws {
    let device = try await DriveDevice.launch()
    _ = try await device.settings.connect(device.world.folder) { _ in .create }
    await device.model.refresh()
    device.model.startMove()
    let connect = try await device.signIn(to: .oneDrive, as: "ada")
    device.files.refuse(.readingChanges)
    await connect.move()
    #expect(connect.failure != nil)
    await device.model.closeConnect()
    guard case .moving = device.model.overview else {
      Issue.record("the interrupted move is not offered: \(device.model.overview)")
      return
    }
    #expect(try device.isSignedIn(to: .oneDrive), "the move still goes there")
    #expect(device.model.signInNeeded?.kind == .oneDrive)
    await device.model.continueMove()
    #expect(device.model.failure?.headline == "Your sign-in to OneDrive no longer works. Sign in again.")
    #expect(device.model.signInNeeded?.kind == .oneDrive)

    await device.model.signInAgain(through: device.pages.signing(in: "bob"))
    #expect(device.model.failure?.headline == Self.errors.presented(SyncSignInError.otherAccount, kind: .oneDrive).headline)
    device.files.refuse(.nothing)
    await device.model.signInAgain(through: device.pages.signing(in: "ada"))

    #expect(device.model.failure == nil, "\(String(describing: device.model.failure))")
    #expect(try device.attached().kind == .oneDrive)
    #expect(device.model.signInNeeded == nil)
    await device.shutDown()
  }

  @Test func shouldWordEverySignInFailureWithoutTheAccountOrTheAnswer() {
    let secret = "code-ada"
    let failures: [SyncSignInError] = [
      .notRegistered(.oneDrive), .notRegistered(.googleDrive), .otherAccount, .oauth(.accessDenied(description: secret)), .oauth(.stateMismatch),
      .oauth(.invalidCallback(secret)), .oauth(.transport(URLError(.timedOut))), .oauth(.tokenRequestRejected(status: 400, error: secret, description: secret)),
      .oauth(.notSignedIn), .oauth(.underlying(secret)), .storage(.unauthenticated), .storage(.unavailable(secret)), .credentials(.unreadable), .credentials(.deviceLocked),
    ]

    for kind in DriveFixture.drives {
      for failure in failures {
        let presented = Self.errors.presented(failure, kind: kind)
        #expect(!presented.headline.isEmpty && !presented.headline.contains(secret), "\(failure.code)")
        #expect(presented.detail?.contains(secret) != true, "\(failure.code)")
      }
      #expect(Self.errors.presented(SyncSignInError.oauth(.reauthorizationRequired), kind: kind).headline.contains("expired"))
    }
    #expect(Self.errors.presented(SyncSignInError.credentials(.keychainUnavailable), kind: .oneDrive).headline == Self.errors.teamlessHeadline)
  }

  /// Two devices share a folder and a keychain; the first, signed in as ada, moves the library to OneDrive and the second hears of it.
  private static func movedToOneDrive(followerClientID: String? = DriveFixture.microsoftID) async throws -> (DriveDevice, DriveDevice) {
    let keychain = InMemoryKeychain()
    let mover = try await DriveDevice.launch(keychain: keychain.device("mac"))
    _ = try await mover.settings.connect(mover.world.folder) { _ in .create }
    let vault = try mover.attached().vault
    let follower = try await DriveDevice.launch(
      server: mover.server, files: mover.files, keychain: keychain.device("phone"), registrations: DriveFixture.registrations(oneDrive: followerClientID))
    _ = try await follower.settings.connect(mover.world.folder) { _ in .join(vault) }
    keychain.deliver()
    let runtime = try follower.settings.runtime
    try await SyncWorld.until("the follower has the key") {
      await runtime.foreground()
      return await runtime.currentPhase?.canSync == true
    }
    await mover.model.refresh()
    mover.model.startMove()
    let connect = try await mover.signIn(to: .oneDrive, as: "ada")
    await connect.move()
    #expect(connect.step.isFinished, "\(connect.step), \(String(describing: connect.failure))")
    await mover.model.closeConnect()
    try await SyncWorld.until("the follower hears of the move", within: .seconds(30)) {
      await runtime.changeNotice()
      guard case .vaultMoved? = await runtime.currentPhase else { return false }
      return true
    }
    await follower.model.refresh()
    return (mover, follower)
  }
}
