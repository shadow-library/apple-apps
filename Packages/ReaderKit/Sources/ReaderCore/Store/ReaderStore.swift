import Foundation
import ShadowCore
import ShadowStore
import ShadowSync

public enum ReaderVaultError: ShadowError, Equatable {
  case invalidName(String)

  public var code: String {
    switch self {
    case .invalidName: "reader_vault.invalid_name"
    }
  }

  public var errorDescription: String? {
    switch self {
    case .invalidName(let name):
      "\"\(name)\" cannot name a library: use 1 to \(ReaderVault.maximumNameLength) ASCII letters, digits, spaces, hyphens or underscores, not starting with a dot or a space and not ending in a store suffix."
    }
  }
}

public struct ReaderVault: Sendable, Equatable {
  public static let defaultName = "Default"
  public static let maximumNameLength = 64

  public let directory: URL
  public let name: String

  public init(directory: URL, name: String = defaultName) throws(ReaderVaultError) {
    guard Self.isValid(name) else { throw .invalidName(name) }
    self.directory = directory
    self.name = name
  }

  public func databaseURL(_ store: ReaderStoreKind) -> URL {
    directory.appending(path: name + store.directorySuffix, directoryHint: .isDirectory).appending(path: store.databaseName, directoryHint: .notDirectory)
  }

  private static func isValid(_ name: String) -> Bool {
    let bytes = Array(name.utf8)
    guard (1...maximumNameLength).contains(bytes.count), bytes.first != UInt8(ascii: "."), bytes.first != UInt8(ascii: " ") else { return false }
    let allowed: [UInt8] = [UInt8(ascii: " "), UInt8(ascii: "-"), UInt8(ascii: "_")]
    guard bytes.allSatisfy({ isAlphanumeric($0) || allowed.contains($0) }) else { return false }
    let folded = name.lowercased()
    return !ReaderStoreKind.allCases.contains { !$0.directorySuffix.isEmpty && folded.hasSuffix($0.directorySuffix) }
  }

  private static func isAlphanumeric(_ byte: UInt8) -> Bool {
    (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte) || (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte) || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
  }
}

extension ReaderStoreKind {
  var directorySuffix: String {
    switch self {
    case .main: ""
    case .content: "-content"
    }
  }

  var databaseName: String {
    switch self {
    case .main: "vault.sqlite"
    case .content: "content.sqlite"
    }
  }
}

public enum ReaderStore {
  public static func open(_ store: ReaderStoreKind, in vault: ReaderVault, wallClock: @escaping @Sendable () -> Date = { Date() }) throws(StoreError) -> VaultStore {
    try open(store, at: .file(vault.databaseURL(store)), wallClock: wallClock)
  }

  public static func openInMemory(_ store: ReaderStoreKind, wallClock: @escaping @Sendable () -> Date = { Date() }) throws(StoreError) -> VaultStore {
    try open(store, at: .inMemory, wallClock: wallClock)
  }

  private static func open(_ store: ReaderStoreKind, at location: StoreLocation, wallClock: @escaping @Sendable () -> Date) throws(StoreError) -> VaultStore {
    try VaultStore.open(location, registry: store.registry, migrations: SyncEngine.migrations, wallClock: wallClock, backup: .adjustable, admittedClasses: [.general])
  }
}
