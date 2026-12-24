import Foundation
import ShadowCore
import ShadowSync
import ShadowSyncRuntime
import ShadowTestSupport
import Testing

@testable import ShadowAppShell

@MainActor
@Suite("Storage chooser", TestTimeLimit.standard)
struct SyncStorageChooserTests {
  private static func chooser(_ device: DriveDevice) async -> SyncStorageChooserModel {
    let chooser = SyncStorageChooserModel(sync: device.settings.sync)
    await chooser.refresh()
    return chooser
  }

  @Test func shouldLeaveOnlyThisDeviceToChooseWhereNothingSyncs() async {
    let chooser = SyncStorageChooserModel(sync: SyncRuntimes(identity: .fixture, factory: nil))

    await chooser.refresh()

    #expect(chooser.selection == .thisDevice)
    #expect(chooser.options.map(\.kind) == SyncProviderKind.allCases)
    #expect(chooser.options.allSatisfy { !chooser.isEnabled($0) && chooser.refusal(of: $0) == "Sync does not run in this copy of Shell Test." })
    chooser.select(.storage(.iCloud))
    #expect(chooser.selection == .thisDevice)
    #expect(await chooser.proceed() == .thisDevice)
  }

  @Test func shouldWaitForSyncToOpenBeforeAStorageCanBeChosen() async throws {
    let world = try SyncWorld(attachesICloudOnFirstUse: false, registrations: DriveFixture.registrations())
    defer { world.remove() }
    let sync = SyncRuntimes(identity: .fixture, factory: { synced, clock in try? world.wiring.runtime(for: synced, trustedClock: clock) }, wiring: world.wiring)
    let chooser = SyncStorageChooserModel(sync: sync)
    await chooser.refresh()
    #expect(chooser.readiness == .starting)
    #expect(chooser.options.allSatisfy { !chooser.isEnabled($0) })

    let (store, clock) = try SyncWorld.openStore()
    await sync.launch(store, trustedClock: clock)
    await chooser.refresh()

    #expect(chooser.readiness == .ready)
    #expect(chooser.options.filter(chooser.isEnabled).map(\.kind) == [.localFolder, .s3, .oneDrive, .googleDrive])
    #expect(chooser.options.first.flatMap(chooser.refusal)?.contains("not set up for iCloud") == true)
    #expect(chooser.selection == nil && !chooser.canContinue)
    await sync.shutDown()
  }

  @Test(arguments: DriveFixture.drives)
  func shouldConnectTheChosenDriveThroughTheSameSteps(_ kind: SyncProviderKind) async throws {
    let device = try await DriveDevice.launch()
    let chooser = await Self.chooser(device)

    chooser.select(.storage(kind))
    #expect(try !chooser.isConnecting && device.settings.location() == .firstUse)
    #expect(await chooser.proceed() == nil)
    #expect(chooser.isConnecting)
    let connect = try #require(chooser.connect)
    await connect.signIn(through: device.pages.answering("error=access_denied"))
    #expect(chooser.failure != nil && chooser.isConnecting)
    await connect.signIn(through: device.pages.signing(in: "ada"))
    #expect(await chooser.finish() == nil)
    await connect.attach(.create)
    await chooser.refresh()
    #expect(chooser.attached == nil, "the finished step is shown until the owner goes on")

    #expect(await chooser.finish() == .connected(kind))

    #expect(chooser.connect == nil)
    #expect(try device.attached().kind == kind && device.isSignedIn(to: kind))
    await device.shutDown()
  }

  @Test func shouldSignOutAgainWhenTheOwnerStaysOnThisDeviceAfterAll() async throws {
    let device = try await DriveDevice.launch()
    let chooser = await Self.chooser(device)
    chooser.select(.storage(.googleDrive))
    _ = await chooser.proceed()
    let connect = try #require(chooser.connect)
    await connect.signIn(through: device.pages.signing(in: "ada"))
    connect.back()
    #expect(!chooser.isConnecting)

    chooser.select(.thisDevice)
    #expect(await chooser.proceed() == .thisDevice)

    #expect(try !device.isSignedIn(to: .googleDrive))
    #expect(try device.settings.location() == .firstUse)
    await device.shutDown()
  }

  @Test func shouldCancelAnIdlePassWhenThePageGoesAway() async throws {
    let device = try await DriveDevice.launch()
    let chooser = await Self.chooser(device)
    chooser.select(.storage(.oneDrive))
    _ = await chooser.proceed()
    let connect = try #require(chooser.connect)
    await connect.signIn(through: device.pages.signing(in: "ada"))

    chooser.leave()

    #expect(chooser.connect == nil)
    await connect.cancelled()
    #expect(try !device.isSignedIn(to: .oneDrive))
    await device.shutDown()
  }

  @Test func shouldConnectAFolderPickedInTheImporter() async throws {
    let device = try await DriveDevice.launch()
    let chooser = await Self.chooser(device)
    chooser.select(.storage(.localFolder))
    #expect(await chooser.proceed() == nil)
    let connect = try #require(chooser.connect)
    #expect(connect.isImporterPresented && !chooser.isConnecting)

    await connect.folderPicked(.success(device.world.folder))
    await connect.attach(.create)

    #expect(await chooser.finish() == .connected(.localFolder))
    await device.shutDown()
  }

  @Test func shouldOfferAChoiceMadeBeforeAsMade() async throws {
    let device = try await DriveDevice.launch()
    try await device.connect(.oneDrive, as: "ada") { _ in .create }

    let chooser = await Self.chooser(device)

    #expect(chooser.attached == .oneDrive && chooser.canContinue)
    #expect(await chooser.proceed() == .connected(.oneDrive))
    #expect(try device.isSignedIn(to: .oneDrive))
    await device.shutDown()
  }

  @Test func shouldNotStayOnThisDeviceBesideAStorageConnectedInAnotherWindow() async throws {
    let device = try await DriveDevice.launch()
    let chooser = await Self.chooser(device)
    chooser.select(.storage(.googleDrive))
    _ = await chooser.proceed()
    let connect = try #require(chooser.connect)
    try await device.connect(.oneDrive, as: "ada") { _ in .create }
    connect.back()
    chooser.select(.thisDevice)

    #expect(await chooser.proceed() == nil, "the connected storage is shown before anything is answered")

    #expect(chooser.attached == .oneDrive && chooser.connect == nil)
    #expect(await chooser.proceed() == .connected(.oneDrive))
    await device.shutDown()
  }

  @Test func shouldEndAPassThatAnotherWindowOvertook() async throws {
    let device = try await DriveDevice.launch()
    let chooser = await Self.chooser(device)
    chooser.select(.storage(.s3))
    _ = await chooser.proceed()
    #expect(chooser.isConnecting)
    try await device.connect(.oneDrive, as: "ada") { _ in .create }

    await chooser.refresh()

    #expect(chooser.attached == .oneDrive && !chooser.isConnecting && chooser.canContinue)
    #expect(try device.isSignedIn(to: .oneDrive))
    await device.shutDown()
  }

  @Test func shouldLeadBackFromAStorageThatDoesNotAnswer() async throws {
    let device = try await DriveDevice.launch()
    let chooser = await Self.chooser(device)
    chooser.select(.storage(.oneDrive))
    _ = await chooser.proceed()
    let connect = try #require(chooser.connect)
    device.files.refuse(.answering)
    let looking = Task { await connect.signIn(through: device.pages.signing(in: "ada")) }
    try await SyncWorld.until("the drive is looked at") { connect.step == .working(.checking) }

    connect.back()
    await looking.value

    #expect(connect.step == .choosing && !chooser.isConnecting && chooser.failure == nil && chooser.canContinue)
    device.files.refuse(.nothing)
    chooser.select(.storage(.googleDrive))
    _ = await chooser.proceed()
    await connect.signIn(through: device.pages.signing(in: "ada"))
    await connect.attach(.create)
    #expect(await chooser.finish() == .connected(.googleDrive))
    #expect(try !device.isSignedIn(to: .oneDrive))
    await device.shutDown()
  }

  @Test func shouldLetTheOwnerUseAnotherStorageThanTheConnectedOne() async throws {
    let device = try await DriveDevice.launch()
    try await device.connect(.oneDrive, as: "ada") { _ in .create }
    let chooser = await Self.chooser(device)
    #expect(chooser.canDisconnect)
    chooser.isAskingToDisconnect = true

    await chooser.disconnect()

    #expect(chooser.attached == nil && !chooser.isAskingToDisconnect && chooser.failure == nil && chooser.selection == nil)
    #expect(try device.settings.location() == .turnedOff(.disconnected))
    #expect(try !device.isSignedIn(to: .oneDrive))
    chooser.select(.storage(.googleDrive))
    _ = await chooser.proceed()
    let connect = try #require(chooser.connect)
    await connect.signIn(through: device.pages.signing(in: "ada"))
    await connect.attach(.create)
    #expect(await chooser.finish() == .connected(.googleDrive))
    await device.shutDown()
  }

  @Test func shouldShowTheConnectedStorageWhileSyncIsStillOpening() async throws {
    let device = try await DriveDevice.launch()
    try await device.connect(.oneDrive, as: "ada") { _ in .create }
    let opening = SyncStorageChooserModel(sync: SyncRuntimes(identity: .fixture, factory: { _, _ in nil }, wiring: device.world.wiring))
    opening.select(.thisDevice)

    #expect(await opening.proceed() == nil)

    #expect(opening.readiness == .starting && opening.attached == .oneDrive && !opening.canDisconnect)
    await device.shutDown()
  }

  @Test func shouldTurnSyncOffToStayOnThisDeviceWhereICloudAttachesOnItsOwn() async throws {
    let clients = CloudKitClients()
    clients.zone.signOut()
    let device = try await SettingsDevice.launch(try SyncWorld(cloudKit: clients.access()))
    #expect(try device.location() == .firstUse)
    let chooser = SyncStorageChooserModel(sync: device.sync)
    await chooser.refresh()

    chooser.select(.thisDevice)
    #expect(await chooser.proceed() == .thisDevice)

    #expect(try device.location() == .turnedOff(.disconnected))
    await device.shutDown()
  }
}
