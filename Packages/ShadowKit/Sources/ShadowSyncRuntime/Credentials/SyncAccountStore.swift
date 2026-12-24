import Foundation
import ShadowKeychain
import ShadowSync

/// Takes the device store, beside the tokens of the sign-in it belongs to: who is signed in is asked once, at sign-in, so that launching offline still knows. Holds the
/// owner's label too, which is therefore never written anywhere else.
public struct SyncAccountStore: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
  private struct Stored: Codable {
    let id: String
    let label: String?
  }

  private let store: any SecureStore

  public init(store: any SecureStore) {
    self.store = store
  }

  public static func itemName(kind: SyncProviderKind, clientID: String) -> String {
    "oauth-account/\(kind.rawValue)/\(clientID)"
  }

  public func load(kind: SyncProviderKind, clientID: String) throws(SyncCredentialError) -> StorageAccount? {
    let data: Data?
    do {
      data = try store.data(forKey: Self.itemName(kind: kind, clientID: clientID))
    } catch {
      throw SyncCredentialError(error)
    }
    guard let data else { return nil }
    guard let stored = try? JSONDecoder().decode(Stored.self, from: data), let account = StorageAccount(id: stored.id, label: stored.label) else { throw .unreadable }
    return account
  }

  public func save(_ account: StorageAccount, kind: SyncProviderKind, clientID: String) throws(SyncCredentialError) {
    guard let data = try? JSONEncoder().encode(Stored(id: account.id, label: account.label)) else { throw .keychain("the account could not be encoded") }
    do {
      try store.setData(data, forKey: Self.itemName(kind: kind, clientID: clientID))
    } catch {
      throw SyncCredentialError(error)
    }
  }

  public func remove(kind: SyncProviderKind, clientID: String) throws(SyncCredentialError) {
    do {
      try store.removeValue(forKey: Self.itemName(kind: kind, clientID: clientID))
    } catch {
      throw SyncCredentialError(error)
    }
  }

  public var description: String { "SyncAccountStore" }

  public var debugDescription: String { description }

  public var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}
