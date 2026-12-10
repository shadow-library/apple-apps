import Foundation
import ShadowCore
import ShadowKeychain

/// What opens a private catalog, sent to that catalog's origin only.
public protocol CatalogCredentials: Sendable {
  func credential(for source: UUID) throws(CatalogError) -> CatalogCredential?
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

/// Credentials kept in the keychain on this device only, never synced, one item per source id. The source record never holds one.
public struct KeychainCatalogCredentials: CatalogCredentials {
  public static let service = "com.shadow.apps.reader.catalog-tokens"

  private let store: any SecureStore

  public init(store: any SecureStore = KeychainCatalogCredentials.keychainStore()) {
    self.store = store
  }

  public static func keychainStore() -> KeychainStore {
    KeychainStore(service: service, scope: .device(.afterFirstUnlockThisDeviceOnly))
  }

  public func credential(for source: UUID) throws(CatalogError) -> CatalogCredential? {
    let data: Data?
    do {
      data = try store.data(forKey: source.lowercasedString)
    } catch {
      throw .credentials(error)
    }
    guard let data else { return nil }
    return try StoredCatalogCredential.decode(data)
  }

  public func save(_ credential: CatalogCredential, for source: UUID) throws(CatalogError) {
    let data = try StoredCatalogCredential.encode(credential)
    do {
      try store.setData(data, forKey: source.lowercasedString)
    } catch {
      throw .credentials(error)
    }
  }

  public func remove(for source: UUID) throws(CatalogError) {
    do {
      try store.removeValue(forKey: source.lowercasedString)
    } catch {
      throw .credentials(error)
    }
  }
}
