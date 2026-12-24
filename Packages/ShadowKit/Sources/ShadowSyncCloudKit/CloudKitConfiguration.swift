import ShadowCore

public struct CloudKitConfiguration: Sendable, Equatable {
  public static let defaultZoneName = "vault-default"
  public static let containerPrefix = "iCloud."
  private static let vaultZoneCount = 99

  public let containerIdentifier: String
  public let zoneName: String

  /// A Debug build launched for a UI test refuses every zone outside `uitest-` (`UITestZoneGuard`).
  public init(containerIdentifier: String, zoneName: String = defaultZoneName) throws(CloudKitConfigurationError) {
    #if DEBUG
      try self.init(containerIdentifier: containerIdentifier, zoneName: zoneName, zoneGuard: .current)
    #else
      try self.init(validating: containerIdentifier, zoneName: zoneName)
    #endif
  }

  #if DEBUG
    init(containerIdentifier: String, zoneName: String, zoneGuard: UITestZoneGuard) throws(CloudKitConfigurationError) {
      try self.init(validating: containerIdentifier, zoneName: zoneName)
      try zoneGuard.admit(self)
    }
  #endif

  private init(validating containerIdentifier: String, zoneName: String) throws(CloudKitConfigurationError) {
    guard containerIdentifier.hasPrefix(Self.containerPrefix), containerIdentifier.count > Self.containerPrefix.count else {
      throw .invalidContainer(containerIdentifier)
    }
    guard !zoneName.isEmpty, !zoneName.hasPrefix("_") else { throw .invalidZoneName(zoneName) }
    self.containerIdentifier = containerIdentifier
    self.zoneName = zoneName
  }

  /// The zones of the container a vault is kept in, this one first: the same in every version, so every device looks in the same places. A vault is in the first
  /// one unless it came back to an iCloud account that still holds, or was made to delete, what the vault left there.
  public var vaultZones: [CloudKitConfiguration] {
    [self] + (2...Self.vaultZoneCount).compactMap { try? CloudKitConfiguration(validating: containerIdentifier, zoneName: "\(zoneName)-\($0)") }
  }
}

public enum CloudKitConfigurationError: ShadowError, Equatable {
  case invalidContainer(String)
  case invalidZoneName(String)
  case engineAlreadyRunning(String)
  case notAVaultZone(String)
  case zoneOutsideUITest(String)
  case clientUnavailableInUITest

  public var code: String {
    switch self {
    case .invalidContainer: "cloudkit.invalid_container"
    case .invalidZoneName: "cloudkit.invalid_zone_name"
    case .engineAlreadyRunning: "cloudkit.engine_already_running"
    case .notAVaultZone: "cloudkit.not_a_vault_zone"
    case .zoneOutsideUITest: "cloudkit.zone_outside_uitest"
    case .clientUnavailableInUITest: "cloudkit.client_unavailable_in_uitest"
    }
  }

  public var errorDescription: String? {
    switch self {
    case .invalidContainer(let identifier): "The CloudKit container \"\(identifier)\" must start with \"iCloud.\" and name the container."
    case .invalidZoneName(let name): "The CloudKit zone name \"\(name)\" must not be empty or start with an underscore."
    case .engineAlreadyRunning(let identifier): "A CloudKit client for \"\(identifier)\" is already running in this process."
    case .notAVaultZone(let name): "The CloudKit zone \"\(name)\" is not one this container keeps a vault in."
    case .zoneOutsideUITest(let name): uiTestRefusal(name)
    case .clientUnavailableInUITest: "UI tests cannot sync through CloudKit yet."
    }
  }
}

/// The refusal of `UITestZoneGuard`. Its error cases exist in Release too, where nothing throws them, so no switch over the errors needs `#if`.
func uiTestRefusal(_ zoneName: String) -> String {
  "A UI test may reach only CloudKit zones starting with \"\(UITestLaunchOptions.zonePrefix)\", not \"\(zoneName)\"."
}
