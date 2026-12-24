import Foundation
import ShadowCore
import ShadowSync
import ShadowSyncCloudKit
import ShadowSyncRuntime
import ShadowSyncS3
import ShadowTestSupport
import SwiftUI
import Synchronization
import Testing

@testable import ShadowAppShell

/// One iCloud account's zones, shared by the devices that are given `access()`; each device reads them with an index of its own.
nonisolated final class CloudKitClients: Sendable {
  private struct State {
    var made = 0
    var zones: [String: FakeCloudKitZone] = [:]
  }

  private let state = Mutex(State())

  static let configuration: CloudKitConfiguration = {
    guard let configuration = try? CloudKitConfiguration(containerIdentifier: "iCloud.com.shadow.apps.shelltest") else { preconditionFailure("fixture container is valid") }
    return configuration
  }()

  static let places = configuration.vaultZones.map { SyncICloudSettings($0) }

  var count: Int { state.withLock(\.made) }

  /// The zone a vault new to iCloud is kept in.
  var zone: FakeCloudKitZone { zone(of: Self.configuration) }

  func zone(of configuration: CloudKitConfiguration) -> FakeCloudKitZone {
    state.withLock { state in
      if let zone = state.zones[configuration.zoneName] { return zone }
      let zone = FakeCloudKitZone(configuration: configuration)
      state.zones[configuration.zoneName] = zone
      return zone
    }
  }

  func access() -> CloudKitAccess {
    CloudKitAccess(
      configuration: Self.configuration, stateStore: { _ in InMemoryCloudKitStateStore() },
      makeClient: { zone, _ throws(CloudKitConfigurationError) in
        self.state.withLock { $0.made += 1 }
        return self.zone(of: zone)
      })
  }
}

@MainActor
@Suite("Sync wiring", TestTimeLimit.standard)
struct SyncWiringTests {
  @Test func shouldReadNoCapabilityFromABuildSignedWithoutATeam() {
    let teamless = SyncCapabilities(infoDictionary: ["CFBundleIdentifier": "com.shadow.apps.shelltest"])

    #expect(teamless == SyncCapabilities())
    #expect(teamless.cloudKit == nil)
    #expect(!teamless.receivesPushes)
    #expect(teamless.sharedKeychainGroup == nil)
  }

  @Test func shouldOfferICloudOnlyWithBothTheContainerAndPushes() {
    let markers: [String: Any] = [
      "CloudKitContainer": "iCloud.com.shadow.apps.shelltest", "PushNotifications": true, "SharedKeychainGroup": "ABCDE12345.com.shadow.apps.shared",
    ]
    let signed = SyncCapabilities(infoDictionary: [SyncCapabilities.infoPlistKey: markers])
    let withoutPushes = SyncCapabilities(infoDictionary: [SyncCapabilities.infoPlistKey: ["CloudKitContainer": "iCloud.com.shadow.apps.shelltest"]])

    #expect(signed.cloudKit == CloudKitClients.configuration)
    #expect(signed.receivesPushes)
    #expect(signed.sharedKeychainGroup == "ABCDE12345.com.shadow.apps.shared")
    #expect(withoutPushes.cloudKit == nil)
  }

  @Test("should register for pushes only with the capability and only in the owner's app launched as itself")
  func shouldRegisterForPushesOnlyInTheOwnersLaunch() {
    let signed = SyncCapabilities(infoDictionary: [SyncCapabilities.infoPlistKey: ["PushNotifications": true]])
    let owner = UITestProcess(arguments: ["/path/to/app"], bundleIdentifier: "com.shadow.apps.shelltest")

    #expect(signed.registersForRemoteNotifications(in: owner))
    #expect(!SyncCapabilities().registersForRemoteNotifications(in: owner))
    #expect(!signed.registersForRemoteNotifications(in: UITestProcess(arguments: ["-ShadowUITest"], bundleIdentifier: "test.shadow.apps.shelltest")))
    #expect(!signed.registersForRemoteNotifications(in: UITestProcess(arguments: [], bundleIdentifier: "test.shadow.apps.shelltest", isHostedByTests: true)))
    #expect(!signed.registersForRemoteNotifications(in: UITestProcess(arguments: [], bundleIdentifier: "com.shadow.apps.shelltest", isHostedByTests: true)))
  }

  @Test(arguments: ["$(AppIdentifierPrefix)com.shadow.apps.shared", ".com.shadow.apps.shared", "abcde12345.com.shadow.apps.shared", "ABCDE12345.", "com.shadow.apps.shared"])
  func shouldKeepKeysInTheAppsOwnGroupWhenTheSharedGroupWasNotExpanded(group: String) {
    #expect(SyncCapabilities.expandedGroup(group) == nil)
    #expect(SyncCapabilities(infoDictionary: [SyncCapabilities.infoPlistKey: ["SharedKeychainGroup": group]]).sharedKeychainGroup == nil)
  }

  @Test func shouldNeverTouchCloudKitInABuildWithoutTheICloudCapability() async throws {
    let world = try SyncWorld()
    defer { world.remove() }
    let live = try SyncWiring.live(identity: .fixture, capabilities: SyncCapabilities(infoDictionary: [:]), bundleIdentifier: "com.shadow.apps.shelltest.tests")
    let environment = try world.wiring.environment()

    #expect(live.cloudKit == nil)
    #expect(world.wiring.cloudKit == nil)
    #expect(environment.automatic == nil)
    #expect(await world.wiring.account(for: .iCloud(SyncICloudSettings(CloudKitClients.configuration))) == .noAccount)
    #expect(throws: StorageError.self) { try world.wiring.provider(for: .iCloud(SyncICloudSettings(CloudKitClients.configuration))) }

    let runtimes = world.runtimes()
    let (store, clock) = try SyncWorld.openStore()
    await runtimes.launch(store, trustedClock: clock)
    #expect(await runtimes.runtime?.currentPhase == .detached)
    await runtimes.shutDown()
  }

  @Test func shouldAttachICloudOnItsOwnOnFirstUseWithOneClientBoundToTheUserRecord() async throws {
    let clients = CloudKitClients()
    clients.zone.signIn("user-one", notify: false)
    let world = try SyncWorld(cloudKit: clients.access())
    defer { world.remove() }
    let runtimes = world.runtimes()
    let (store, clock) = try SyncWorld.openStore()

    await runtimes.phaseChanged(.active)
    await runtimes.launch(store, trustedClock: clock)

    try await SyncWorld.until("iCloud is attached and up to date") { runtimes.status == .upToDate }
    let location = try SyncLocationStore(url: world.wiring.paths.location, outside: [world.wiring.paths.vaultDirectory]).load()
    guard case .attached(let attached) = location else {
      Issue.record("expected an attached location, found \(location)")
      return
    }
    #expect(attached.settings == .iCloud(SyncICloudSettings(CloudKitClients.configuration)))
    #expect(attached.account == SyncAccountBinding(kind: .iCloud, account: "user-one"))
    #expect(clients.count == 1)
    await runtimes.shutDown()
  }

  @Test func shouldReportNoAccountWhileSignedOutAndRefuseAnotherContainer() async throws {
    let clients = CloudKitClients()
    clients.zone.signOut()
    let access = clients.access()
    guard let other = try? CloudKitConfiguration(containerIdentifier: "iCloud.com.shadow.apps.other") else { return }

    #expect(await access.account() == .noAccount)
    #expect(throws: StorageError.self) { try access.provider(for: SyncICloudSettings(other)) }
    _ = try access.provider(for: access.settings)
    #expect(clients.count == 1)
  }

  @Test func shouldKeepOneProviderForEachZoneAVaultCanBeInAndRefuseEveryOtherZone() throws {
    let clients = CloudKitClients()
    let access = clients.access()
    let unknown = try CloudKitConfiguration(containerIdentifier: CloudKitClients.configuration.containerIdentifier, zoneName: "drafts")
    #expect(access.places.first == access.settings)

    let (first, second) = (try access.provider(for: access.places[0]), try access.provider(for: access.places[1]))

    #expect(first !== second)
    #expect(try access.provider(for: access.places[0]) === first && access.provider(for: access.places[1]) === second)
    #expect(clients.count == 2)
    #expect(throws: StorageError.self) { try access.provider(for: SyncICloudSettings(unknown)) }
  }

  @Test func shouldKeepTheIndexOfEachZoneInAFileOfItsOwn() throws {
    let world = try SyncWorld()
    defer { world.remove() }
    let paths = world.wiring.paths
    let files = CloudKitClients.configuration.vaultZones.dropFirst().map { paths.cloudKitIndex(ofZone: $0.zoneName) }

    #expect(paths.cloudKitIndex.lastPathComponent == "cloudkit-index.json")
    #expect(files.first?.lastPathComponent == "cloudkit-index-vault-default-2.json")
    #expect(Set(files + [paths.cloudKitIndex]).count == files.count + 1)
    #expect(files.allSatisfy { $0.deletingLastPathComponent() == paths.cloudKitIndex.deletingLastPathComponent() })
  }

  @Test func shouldNeedStoredCredentialsForS3AndNoAccountForALocalFolder() async throws {
    let world = try SyncWorld()
    defer { world.remove() }
    let s3 = SyncS3Settings(try S3Configuration(endpoint: try #require(URL(string: "https://s3.example.com")), region: "eu-west-1", bucket: "novels"))

    #expect(throws: StorageError.unauthenticated) { try world.wiring.provider(for: .s3(s3)) }
    #expect(await world.wiring.account(for: .s3(s3)) == .available(nil))
    #expect(await world.wiring.account(for: .localFolder(SyncLocalFolderSettings(url: world.folder))) == .available(nil))
  }
}
