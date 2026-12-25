import Foundation
import ShadowCore
import ShadowKeychain
import ShadowSync
import ShadowSyncRuntime
import ShadowTestSupport
import Testing

@testable import ShadowAppShell

@MainActor
@Suite("Moving to iCloud and back in Sync Settings", TestTimeLimit.standard)
struct SyncICloudMoveTests {
  /// Devices of one owner: one iCloud account, one drive account, one keychain.
  @MainActor
  private struct World {
    let keychain = InMemoryKeychain()
    let clients = CloudKitClients()
    let server = FakeSignIn()
    let files = DriveFiles()

    func device(_ name: String) async throws -> DriveDevice {
      let device = keychain.device(name)
      keychain.deliver()
      return try await DriveDevice.launch(server: server, files: files, keychain: device, cloudKit: clients.access())
    }

    /// Turns sync with iCloud on, which asks nothing more.
    func connectICloud(_ device: DriveDevice) async throws {
      device.model.startConnect()
      let connect = try #require(device.model.connect)
      await connect.choose(.iCloud)
      #expect(connect.step.isFinished, "\(connect.step), \(String(describing: connect.failure))")
      await device.model.closeConnect()
    }

    func moveToICloud(_ device: DriveDevice) async throws {
      try await settle(device)
      device.model.startMove()
      let connect = try #require(device.model.connect)
      #expect(connect.options.first { $0.kind == .iCloud }?.isAvailable == true)
      await connect.choose(.iCloud)
      guard case .confirmingMove = connect.step else {
        Issue.record("iCloud was not offered for the move: \(connect.step), \(String(describing: connect.failure))")
        return
      }
      await connect.move()
      #expect(connect.step.isFinished, "\(connect.step), \(String(describing: connect.failure))")
      await device.model.closeConnect()
      try await settle(device)
    }

    func settle(_ device: DriveDevice) async throws {
      let runtime = try device.settings.runtime
      try await SyncWorld.until("the device is up to date", within: .seconds(30)) {
        await runtime.foreground()
        return runtime.status == .upToDate
      }
      await device.model.refresh()
    }

    func hearsOfAMove(_ device: DriveDevice) async throws -> VaultMoveNotice {
      let runtime = try device.settings.runtime
      try await SyncWorld.until("the device hears of the move", within: .seconds(30)) {
        await runtime.changeNotice()
        guard case .vaultMoved? = await runtime.currentPhase else { return false }
        return true
      }
      await device.model.refresh()
      guard case .attached(_, .vaultMoved(let notice)?) = device.model.overview else {
        Issue.record("the settings do not show the move: \(device.model.overview)")
        throw SettingsTestError.notAttached
      }
      return notice
    }

    func sees(_ title: String, _ device: DriveDevice) async throws {
      let runtime = try device.settings.runtime
      try await SyncWorld.until("“\(title)” arrives", within: .seconds(30)) {
        await runtime.changeNotice()
        return try await ShellStore.titles(in: device.settings.store).contains(title)
      }
    }
  }

  private static let places = CloudKitClients.places.map(SyncProviderSettings.iCloud)

  @Test func shouldMoveFromICloudToADriveAndBackAndLeadAnotherDeviceThere() async throws {
    let world = World()
    let mac = try await world.device("mac")
    try await world.connectICloud(mac)
    #expect(try mac.attached().settings == Self.places[0])
    let vault = try mac.attached().vault
    try await mac.writeUploaded("Ashfall")
    let phone = try await world.device("phone")
    try await world.connectICloud(phone)
    #expect(try phone.attached().vault == vault)
    try await world.sees("Ashfall", phone)

    try await mac.move(to: .oneDrive, as: "ada")
    try await mac.writeUploaded("Emberwake")
    try await world.moveToICloud(mac)
    #expect(try mac.attached().settings == Self.places[1] && mac.attached().vault == vault)
    #expect(try !mac.isSignedIn(to: .oneDrive))
    try await mac.writeUploaded("Tidebreak")

    await phone.model.startFollow(try await world.hearsOfAMove(phone))
    let toDrive = try #require(phone.model.connect)
    await toDrive.signIn(through: phone.pages.signing(in: "ada"))
    #expect(toDrive.step.isFinished, "\(toDrive.step), \(String(describing: toDrive.failure))")
    await phone.model.closeConnect()
    await phone.model.startFollow(try await world.hearsOfAMove(phone))
    let toICloud = try #require(phone.model.connect)
    #expect(toICloud.step.isFinished, "\(toICloud.step), \(String(describing: toICloud.failure))")
    await phone.model.closeConnect()
    #expect(try phone.attached().settings == Self.places[1])
    for title in ["Ashfall", "Emberwake", "Tidebreak"] { try await world.sees(title, phone) }

    let tablet = try await world.device("tablet")
    try await world.connectICloud(tablet)
    #expect(try tablet.attached().settings == Self.places[1], "a new device goes where the library is in use")
    try await world.sees("Tidebreak", tablet)
    for device in [tablet, phone] { await device.settings.shutDown() }
    await mac.shutDown()
  }

  @Test func shouldConnectToICloudWhereTheVaultIsWhenTheDriveBetweenIsGone() async throws {
    let world = World()
    let mac = try await world.device("mac")
    try await world.connectICloud(mac)
    let phone = try await world.device("phone")
    try await world.connectICloud(phone)
    try await phone.writeUploaded("Ashfall")
    try await world.sees("Ashfall", mac)
    try await mac.move(to: .oneDrive, as: "ada")
    try await world.moveToICloud(mac)
    try FileManager.default.removeItem(at: world.files.folder(.oneDrive, of: "ada"))

    await phone.model.startFollow(try await world.hearsOfAMove(phone))
    let follow = try #require(phone.model.connect)
    await follow.signIn(through: phone.pages.signing(in: "ada"))
    #expect(follow.failure?.headline == SyncSettingsErrors(app: .fixture).presented(SyncMoveError.targetMissingVault, kind: .oneDrive).headline)
    await phone.model.closeConnect()
    await phone.model.disconnect()
    #expect(phone.model.failure == nil)
    try await SyncWorld.writeNote("Emberwake", in: phone.settings.store)
    try await world.connectICloud(phone)

    #expect(try phone.attached().settings == Self.places[1])
    try await world.sees("Emberwake", mac)
    try await world.settle(phone)
    await phone.settings.shutDown()
    await mac.shutDown()
  }
}
