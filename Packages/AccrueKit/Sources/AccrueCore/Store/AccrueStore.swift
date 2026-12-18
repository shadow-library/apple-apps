import Foundation
import ShadowCore
import ShadowStore
import ShadowSync

public enum AccrueVaultError: ShadowError, Equatable {
  case invalidName(String)

  public var code: String {
    switch self {
    case .invalidName: "accrue_vault.invalid_name"
    }
  }

  public var errorDescription: String? {
    switch self {
    case .invalidName(let name):
      "\"\(name)\" cannot name a vault: use 1 to \(AccrueVault.maximumNameLength) ASCII letters, digits, spaces, hyphens or underscores, not starting with a space."
    }
  }
}

public struct AccrueVault: Sendable, Equatable {
  public static let defaultName = "Default"
  public static let maximumNameLength = 64

  private static let databaseName = "vault.sqlite"

  public let directory: URL
  public let name: String

  public init(directory: URL, name: String = defaultName) throws(AccrueVaultError) {
    guard Self.isValid(name) else { throw .invalidName(name) }
    self.directory = directory
    self.name = name
  }

  public var databaseURL: URL {
    directory.appending(path: name, directoryHint: .isDirectory).appending(path: Self.databaseName, directoryHint: .notDirectory)
  }

  private static func isValid(_ name: String) -> Bool {
    let bytes = Array(name.utf8)
    guard (1...maximumNameLength).contains(bytes.count), bytes.first != UInt8(ascii: " ") else { return false }
    return bytes.allSatisfy(isAllowed)
  }

  private static func isAllowed(_ byte: UInt8) -> Bool {
    switch byte {
    case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "0")...UInt8(ascii: "9"): true
    case UInt8(ascii: " "), UInt8(ascii: "-"), UInt8(ascii: "_"): true
    default: false
    }
  }
}

public enum AccrueStore {
  public static func open(_ vault: AccrueVault, wallClock: @escaping @Sendable () -> Date = { Date() }) throws(StoreError) -> VaultStore {
    try open(at: .file(vault.databaseURL), wallClock: wallClock)
  }

  public static func openInMemory(wallClock: @escaping @Sendable () -> Date = { Date() }) throws(StoreError) -> VaultStore {
    try open(at: .inMemory, wallClock: wallClock)
  }

  private static func open(at location: StoreLocation, wallClock: @escaping @Sendable () -> Date) throws(StoreError) -> VaultStore {
    try VaultStore.open(
      location, registry: AccrueSchema.registry, migrations: SyncEngine.migrations, wallClock: wallClock, backup: .adjustable, admittedClasses: [.general])
  }
}
