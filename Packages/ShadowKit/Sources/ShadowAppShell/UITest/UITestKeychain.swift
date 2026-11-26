#if DEBUG
  import Foundation
  import ShadowKeychain
  import Synchronization

  /// Debug builds only: the keychain of a process in UI-test mode, in memory and shared by every store of one service, as the real keychain is, so nothing
  /// reaches the login keychain or iCloud Keychain.
  nonisolated final class UITestKeychain: Sendable {
    private let items = Mutex<[String: [String: Data]]>([:])

    func store(service: String) -> any SecureStore {
      Store(service: service, keychain: self)
    }

    fileprivate func withItems<Result>(of service: String, _ body: (inout [String: Data]) -> Result) -> Result {
      items.withLock { body(&$0[service, default: [:]]) }
    }

    private struct Store: SecureStore {
      let service: String
      let keychain: UITestKeychain

      func data(forKey key: String) throws(SecureStoreError) -> Data? {
        keychain.withItems(of: service) { $0[key] }
      }

      func setData(_ data: Data, forKey key: String) throws(SecureStoreError) {
        keychain.withItems(of: service) { $0[key] = data }
      }

      func insertData(_ data: Data, forKey key: String) throws(SecureStoreError) -> Bool {
        keychain.withItems(of: service) { items in
          guard items[key] == nil else { return false }
          items[key] = data
          return true
        }
      }

      func removeValue(forKey key: String) throws(SecureStoreError) {
        _ = keychain.withItems(of: service) { $0.removeValue(forKey: key) }
      }

      func allKeys() throws(SecureStoreError) -> [String] {
        keychain.withItems(of: service) { $0.keys.sorted() }
      }
    }
  }
#endif
