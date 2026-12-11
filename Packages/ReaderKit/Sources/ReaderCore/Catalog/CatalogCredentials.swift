import Foundation
import ShadowCore
import ShadowKeychain
import Synchronization

/// What opens a private catalog, sent to that catalog's origin only. One saved for another address than the source has now is an error, never nil.
public protocol CatalogCredentials: Sendable {
  func credential(for source: UUID, at address: SourceURL) throws(CatalogError) -> CatalogCredential?
}

public enum CatalogToken {
  /// RFC 6750's `b64token` characters.
  public static func isValid(_ token: String) -> Bool {
    let bytes = Array(token.utf8)
    guard (1...CatalogLimits.tokenBytes).contains(bytes.count), bytes.first != UInt8(ascii: "=") else { return false }
    return bytes.drop(while: { $0 != UInt8(ascii: "=") }).allSatisfy { $0 == UInt8(ascii: "=") }
      && bytes.allSatisfy { byte in
        switch byte {
        case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "0")...UInt8(ascii: "9"): true
        case UInt8(ascii: "-"), UInt8(ascii: "."), UInt8(ascii: "_"), UInt8(ascii: "~"), UInt8(ascii: "+"), UInt8(ascii: "/"), UInt8(ascii: "="): true
        default: false
        }
      }
  }
}

/// Credentials kept in the keychain on this device only, never synced, one item per source id with the address it was saved for. The source record never
/// holds one.
public struct KeychainCatalogCredentials: CatalogCredentials {
  public static let service = "com.shadow.apps.reader.catalog-tokens"
  /// Binding an item is a read, then a write, which would otherwise undo a save or a removal made in between.
  private static let changes = Mutex(())

  private let store: any SecureStore

  public init(store: any SecureStore = KeychainCatalogCredentials.keychainStore()) {
    self.store = store
  }

  public static func keychainStore() -> KeychainStore {
    KeychainStore(service: service, scope: .device(.afterFirstUnlockThisDeviceOnly))
  }

  /// An item an earlier build saved names no address, so it is bound to this one. It stays usable when the rewrite fails, and the next read tries again.
  public func credential(for source: UUID, at address: SourceURL) throws(CatalogError) -> CatalogCredential? {
    try Self.changes.withLock { _ throws(CatalogError) in
      switch try item(for: source) {
      case nil: return nil
      case .bound(let saved): return try saved.credential(for: address)
      case .unbound(let credential):
        try? write(BoundCatalogCredential(credential, to: address), for: source)
        return credential
      }
    }
  }

  /// Reads as ``credential(for:at:)`` does and binds nothing, for a screen that only says what is saved.
  public func peek(for source: UUID, at address: SourceURL) throws(CatalogError) -> CatalogCredential? {
    switch try item(for: source) {
    case nil: nil
    case .bound(let saved): try saved.credential(for: address)
    case .unbound(let credential): credential
    }
  }

  public func save(_ credential: CatalogCredential, for source: UUID, at address: SourceURL) throws(CatalogError) {
    try Self.changes.withLock { _ throws(CatalogError) in try write(BoundCatalogCredential(credential, to: address), for: source) }
  }

  public func remove(for source: UUID) throws(CatalogError) {
    try Self.changes.withLock { _ throws(CatalogError) in
      do throws(SecureStoreError) {
        try store.removeValue(forKey: source.lowercasedString)
      } catch {
        throw .credentials(error)
      }
    }
  }

  private func item(for source: UUID) throws(CatalogError) -> StoredCatalogCredential? {
    let data: Data?
    do {
      data = try store.data(forKey: source.lowercasedString)
    } catch {
      throw .credentials(error)
    }
    guard let data else { return nil }
    return try StoredCatalogCredential(decoding: data)
  }

  private func write(_ saved: BoundCatalogCredential, for source: UUID) throws(CatalogError) {
    let data = try StoredCatalogCredential.encode(saved)
    do {
      try store.setData(data, forKey: source.lowercasedString)
    } catch {
      throw .credentials(error)
    }
  }
}
