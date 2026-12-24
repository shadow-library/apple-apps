import CloudKit
import Foundation
import ShadowCore
import ShadowSync
import ShadowTestSupport
import Testing

@testable import ShadowSyncCloudKit

@Suite("UITestZoneGuard", TestTimeLimit.quick)
struct UITestZoneGuardTests {
  private static let container = "iCloud.com.shadow.apps.guardtest"
  private static let uiTestLaunches = [["-ShadowUITest"], ["-ShadowUITest", "-ShadowUITestVault", "bogus"], ["-ShadowUITestScenario", "fresh"], ["-ShadowUITestBogus"]]
  private static let ownerZones = ["vault-default", "UITEST-run", "uitestrun", "run-uitest-", "uitest"]
  private static let zoneOperations = FakeCloudKitZone.Operation.allCases.filter { ![.accountStatus, .currentUser].contains($0) }

  @Test("should refuse every zone outside uitest- for each zone operation in UI-test mode, whether or not the options parse", arguments: uiTestLaunches)
  func shouldRefuseOwnerZonesInUITestMode(arguments: [String]) async throws {
    for zoneName in Self.ownerZones {
      let fake = FakeCloudKitZone(configuration: try CloudKitConfiguration(containerIdentifier: Self.container, zoneName: zoneName))
      let zone = UITestGuardedZone(fake, zoneGuard: UITestZoneGuard(UITestProcess(arguments: arguments)))

      for operation in Self.zoneOperations {
        await #expect(throws: CloudKitZoneError.zoneOutsideUITest(zoneName), "\(operation) of \(zoneName)") { try await Self.call(operation, on: zone) }
        #expect(fake.callCount(operation) == 0, "\(operation) of \(zoneName) reached the zone")
      }
    }
  }

  @Test("should let a uitest- zone through to every operation in UI-test mode")
  func shouldAllowUITestZones() async throws {
    let fake = FakeCloudKitZone(configuration: try CloudKitConfiguration(containerIdentifier: Self.container, zoneName: "uitest-x"))
    let zone = UITestGuardedZone(fake, zoneGuard: UITestZoneGuard(UITestProcess(arguments: ["-ShadowUITest"])))

    for operation in Self.zoneOperations {
      try await Self.call(operation, on: zone)
      #expect(fake.callCount(operation) == 1, "\(operation)")
    }
  }

  @Test("should change nothing outside UI-test mode")
  func shouldIgnoreOrdinaryLaunches() async throws {
    let fake = FakeCloudKitZone(configuration: try CloudKitConfiguration(containerIdentifier: Self.container))
    let zone = UITestGuardedZone(fake, zoneGuard: UITestZoneGuard(UITestProcess(arguments: ["-ShadowDemo", "-AppleLanguages", "(en)"])))

    for operation in Self.zoneOperations {
      try await Self.call(operation, on: zone)
      #expect(fake.callCount(operation) == 1, "\(operation)")
    }
  }

  @Test("should refuse the owner's zones in the .uitest bundle without UI-test arguments, as a test host too, and leave the owner's app alone")
  func shouldGuardTheUITestBundle() async throws {
    let fake = FakeCloudKitZone(configuration: try CloudKitConfiguration(containerIdentifier: Self.container))
    let launchedByHand = UITestProcess(arguments: ["/path/to/app"], bundleIdentifier: "test.shadow.apps.guardtest")
    let zone = UITestGuardedZone(fake, zoneGuard: UITestZoneGuard(launchedByHand))

    await #expect(throws: CloudKitZoneError.zoneOutsideUITest("vault-default")) { try await zone.ensureZone() }
    #expect(fake.callCount(.ensureZone) == 0)
    let testHost = UITestProcess(arguments: [], bundleIdentifier: "test.shadow.apps.guardtest", isHostedByTests: true)
    let hostedZone = UITestGuardedZone(fake, zoneGuard: UITestZoneGuard(testHost))
    await #expect(throws: CloudKitZoneError.zoneOutsideUITest("vault-default")) { try await hostedZone.save([], mode: .ifAbsent) }
    #expect(fake.callCount(.save) == 0)
    #expect(throws: CloudKitConfigurationError.clientUnavailableInUITest) {
      try UITestZoneGuard(testHost).admitClient(for: try CloudKitConfiguration(containerIdentifier: Self.container, zoneName: "uitest-x"))
    }
    #expect(!UITestZoneGuard(UITestProcess(arguments: [], bundleIdentifier: "com.shadow.apps.guardtest")).isEnforced)
    #expect(throws: CloudKitConfigurationError.zoneOutsideUITest("vault-default")) {
      try UITestZoneGuard.$process.withValue(launchedByHand) { try CloudKitConfiguration(containerIdentifier: Self.container) }
    }
  }

  @Test("should pass account questions through, since they name no zone")
  func shouldPassAccountCalls() async throws {
    let fake = FakeCloudKitZone(configuration: try CloudKitConfiguration(containerIdentifier: Self.container))
    let zone = UITestGuardedZone(fake, zoneGuard: UITestZoneGuard(UITestProcess(arguments: ["-ShadowUITest"])))

    #expect(try await zone.accountStatus() == .available)
    #expect(try await zone.currentUserRecordName() == "user-1")
  }

  @Test("should refuse to configure a zone outside uitest- in UI-test mode", arguments: uiTestLaunches)
  func shouldRefuseOwnerConfigurations(arguments: [String]) {
    let zoneGuard = UITestZoneGuard(UITestProcess(arguments: arguments))

    for zoneName in Self.ownerZones {
      #expect(throws: CloudKitConfigurationError.zoneOutsideUITest(zoneName)) {
        try CloudKitConfiguration(containerIdentifier: Self.container, zoneName: zoneName, zoneGuard: zoneGuard)
      }
    }
    #expect(throws: CloudKitConfigurationError.zoneOutsideUITest("vault-default")) {
      try CloudKitConfiguration(containerIdentifier: Self.container, zoneName: CloudKitConfiguration.defaultZoneName, zoneGuard: zoneGuard)
    }
  }

  @Test("should configure a uitest- zone in UI-test mode and any zone outside it")
  func shouldAllowConfigurations() throws {
    let uiTest = try CloudKitConfiguration(containerIdentifier: Self.container, zoneName: "uitest-x", zoneGuard: UITestZoneGuard(UITestProcess(arguments: ["-ShadowUITest"])))
    let ordinary = try CloudKitConfiguration(containerIdentifier: Self.container, zoneName: "vault-default", zoneGuard: UITestZoneGuard(UITestProcess(arguments: [])))

    #expect(uiTest.zoneName == "uitest-x")
    #expect(ordinary.zoneName == "vault-default")
  }

  @Test("should check the zone name's format before the guard")
  func shouldValidateBeforeGuarding() {
    #expect(throws: CloudKitConfigurationError.invalidZoneName("")) {
      try CloudKitConfiguration(containerIdentifier: Self.container, zoneName: "", zoneGuard: UITestZoneGuard(UITestProcess(arguments: ["-ShadowUITest"])))
    }
  }

  @Test("should name the refusal with its own code")
  func shouldCodeTheRefusal() {
    #expect(CloudKitZoneError.zoneOutsideUITest("vault-default").code == "cloudkit.zone_outside_uitest")
    #expect(CloudKitConfigurationError.zoneOutsideUITest("vault-default").code == "cloudkit.zone_outside_uitest")
    #expect(CloudKitConfigurationError.clientUnavailableInUITest.code == "cloudkit.client_unavailable_in_uitest")
    #expect(CloudKitIndex.storageError(.zoneOutsideUITest("vault-default")) == .unavailable(uiTestRefusal("vault-default")))
  }

  @Test("should refuse the owner's zone through the public configuration in a UI-test process", arguments: uiTestLaunches)
  func shouldGuardThePublicConfiguration(arguments: [String]) throws {
    let admitted = try UITestZoneGuard.$process.withValue(UITestProcess(arguments: arguments)) {
      #expect(throws: CloudKitConfigurationError.zoneOutsideUITest("vault-default")) { try CloudKitConfiguration(containerIdentifier: Self.container) }
      return try CloudKitConfiguration(containerIdentifier: Self.container, zoneName: "uitest-x")
    }
    #expect(admitted.zoneName == "uitest-x")
  }

  @Test("should make no CloudKit client in a UI-test process, whatever its zone", arguments: uiTestLaunches)
  func shouldMakeNoClientInUITestMode(arguments: [String]) throws {
    let owner = try CloudKitConfiguration(containerIdentifier: Self.container)
    let engineState = FileManager.default.temporaryDirectory.appending(path: "UITestZoneGuardTests-\(UUID().uuidString).json")

    try UITestZoneGuard.$process.withValue(UITestProcess(arguments: arguments)) {
      let uiTest = try CloudKitConfiguration(containerIdentifier: Self.container, zoneName: "uitest-x")
      #expect(throws: CloudKitConfigurationError.clientUnavailableInUITest) { try CKZoneClient(configuration: uiTest, engineStateURL: engineState) }
      #expect(throws: CloudKitConfigurationError.zoneOutsideUITest("vault-default")) { try CKZoneClient(configuration: owner, engineStateURL: engineState) }
    }
  }

  @Test("should guard the client's zone calls with the guard it was made with")
  func shouldGuardTheClientsZone() async throws {
    let fake = FakeCloudKitZone(configuration: try CloudKitConfiguration(containerIdentifier: Self.container))

    await #expect(throws: CloudKitZoneError.zoneOutsideUITest("vault-default")) {
      try await CKZoneClient.guarded(fake, zoneGuard: UITestZoneGuard(UITestProcess(arguments: ["-ShadowUITest"]))).ensureZone()
    }
    #expect(fake.callCount(.ensureZone) == 0)
    try await CKZoneClient.guarded(fake, zoneGuard: UITestZoneGuard(UITestProcess(arguments: []))).ensureZone()
    #expect(fake.callCount(.ensureZone) == 1)
  }

  @Test("should let the sync engine fetch only the admitted zones in UI-test mode, never every other zone")
  func shouldNarrowTheEngineScope() {
    let enforced = UITestZoneGuard(UITestProcess(arguments: ["-ShadowUITest"]))
    let uiTestZone = CKRecordZone.ID(zoneName: "uitest-x", ownerName: CKCurrentUserDefaultName)
    let ownerZone = CKRecordZone.ID(zoneName: "vault-default", ownerName: CKCurrentUserDefaultName)

    #expect(enforced.fetchScope(excluding: [uiTestZone]) == .zoneIDs([uiTestZone]))
    #expect(enforced.fetchScope(excluding: [ownerZone]) == .zoneIDs([]))
    #expect(enforced.fetchScope(excluding: [ownerZone, uiTestZone]) == .zoneIDs([uiTestZone]))
    #expect(UITestZoneGuard(UITestProcess(arguments: [])).fetchScope(excluding: [ownerZone]) == .allExcluding([ownerZone]))
    UITestZoneGuard.$process.withValue(UITestProcess(arguments: ["-ShadowUITest"])) {
      #expect(CKSyncEngineBridge.fetchScope(excluding: [uiTestZone]) == .zoneIDs([uiTestZone]))
    }
    #expect(CKSyncEngineBridge.fetchScope(excluding: [ownerZone]) == .allExcluding([ownerZone]))
  }

  private static func call(_ operation: FakeCloudKitZone.Operation, on zone: any CloudKitZoneClient) async throws {
    let name = CloudKitRecordName("guard-record")
    switch operation {
    case .ensureZone: try await zone.ensureZone()
    case .fetchChanges: _ = try await zone.fetchChanges(since: nil)
    case .fetch: _ = try await zone.fetch([name])
    case .save: _ = try await zone.save([CloudKitObjectRecord(name: name, path: "objects/guard", size: 1, payload: .inline(Data([1])))], mode: .overwrite)
    case .delete: _ = try await zone.delete([name])
    case .accountStatus: _ = try await zone.accountStatus()
    case .currentUser: _ = try await zone.currentUserRecordName()
    }
  }
}
