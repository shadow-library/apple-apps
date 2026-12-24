import ShadowSyncCloudKit
import Testing

@Suite("CloudKitConfiguration", TestTimeLimit.quick)
struct CloudKitConfigurationTests {
  @Test("should keep the container and default to the vault zone")
  func defaultsZone() throws {
    let configuration = try CloudKitConfiguration(containerIdentifier: "iCloud.com.shadow.apps.novelforge")

    #expect(configuration.containerIdentifier == "iCloud.com.shadow.apps.novelforge")
    #expect(configuration.zoneName == "vault-default")
  }

  @Test("should refuse a container without the iCloud prefix or a name")
  func refusesContainers() {
    #expect(throws: CloudKitConfigurationError.invalidContainer("com.shadow.apps.novelforge")) { try CloudKitConfiguration(containerIdentifier: "com.shadow.apps.novelforge") }
    #expect(throws: CloudKitConfigurationError.invalidContainer("iCloud.")) { try CloudKitConfiguration(containerIdentifier: "iCloud.") }
  }

  @Test("should refuse an empty zone name and one CloudKit reserves")
  func refusesZones() {
    #expect(throws: CloudKitConfigurationError.invalidZoneName("")) { try CloudKitConfiguration(containerIdentifier: "iCloud.com.shadow.apps.a", zoneName: "") }
    #expect(throws: CloudKitConfigurationError.invalidZoneName("_defaultZone")) {
      try CloudKitConfiguration(containerIdentifier: "iCloud.com.shadow.apps.a", zoneName: "_defaultZone")
    }
  }

  @Test("should name the same vault zones in every version, the first one first, and keep a UI test's prefix")
  func shouldNameTheVaultZones() throws {
    let zones = try CloudKitConfiguration(containerIdentifier: "iCloud.com.shadow.apps.a").vaultZones
    let uiTest = try CloudKitConfiguration(containerIdentifier: "iCloud.com.shadow.apps.a", zoneName: "uitest-x").vaultZones

    #expect(zones.count == 99)
    #expect(zones.prefix(3).map(\.zoneName) == ["vault-default", "vault-default-2", "vault-default-3"])
    #expect(zones.last?.zoneName == "vault-default-99")
    #expect(Set(zones.map(\.containerIdentifier)) == ["iCloud.com.shadow.apps.a"])
    #expect(uiTest.allSatisfy { $0.zoneName.hasPrefix("uitest-") })
  }
}
