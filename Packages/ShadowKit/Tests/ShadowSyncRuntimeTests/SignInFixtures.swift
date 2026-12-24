import Foundation
import ShadowKeychain
import ShadowSync
import ShadowTestSupport
import Synchronization

@testable import ShadowSyncRuntime

extension FakeSignIn {
  static func callback(_ request: SyncSignInRequest, owner: String) throws -> URL {
    try callback(for: request.url, owner: owner)
  }
}

/// Refuses the write number `failing` and every one after it until `heal()`, as a keychain that locks on the way through.
final class FailingSecureStore: SecureStore {
  private struct State {
    var writes = 0
    var failing: Int?
  }

  private static let refused = SecureStoreError.unexpectedStatus(-25_308)

  let inner = InMemorySecureStore()
  private let state = Mutex(State())

  func fail(atWrite number: Int) {
    state.withLock { $0 = State(failing: number) }
  }

  /// The writes since the last call that were let through.
  func heal() -> Int {
    state.withLock { state in
      defer { state = State() }
      return state.writes
    }
  }

  func data(forKey key: String) throws(SecureStoreError) -> Data? { try inner.data(forKey: key) }

  func setData(_ data: Data, forKey key: String) throws(SecureStoreError) {
    try admit()
    try inner.setData(data, forKey: key)
  }

  func insertData(_ data: Data, forKey key: String) throws(SecureStoreError) -> Bool {
    try admit()
    return try inner.insertData(data, forKey: key)
  }

  func removeValue(forKey key: String) throws(SecureStoreError) {
    try admit()
    try inner.removeValue(forKey: key)
  }

  func allKeys() throws(SecureStoreError) -> [String] { try inner.allKeys() }

  private func admit() throws(SecureStoreError) {
    let refuses = state.withLock { state in
      if let failing = state.failing, state.writes >= failing { return true }
      state.writes += 1
      return false
    }
    if refuses { throw Self.refused }
  }
}

enum SignInFixture {
  static let microsoftID = "0f8fad5b-d9cb-469f-a165-70867728950e"
  static let googleID = "1234-abcd.apps.googleusercontent.com"
  static let kinds: [SyncProviderKind] = [.oneDrive, .googleDrive]

  static var folder: VaultFolderName {
    guard let folder = VaultFolderName("Vault") else { preconditionFailure("fixture folder is valid") }
    return folder
  }

  static func registrations() throws -> SyncProviderRegistrations {
    try SyncProviderRegistrations(oneDriveClientID: microsoftID, oneDriveRedirectURI: "msauth.com.shadow.apps.test://auth", googleDriveClientID: googleID)
  }

  static func settings(_ kind: SyncProviderKind) throws -> SyncProviderSettings {
    guard let settings = try registrations().settings(for: kind, vaultFolder: folder) else { throw RuntimeFixtureFailure("\(kind) takes no registration") }
    return settings
  }

  static func binding(_ kind: SyncProviderKind, _ owner: String) -> SyncAccountBinding {
    SyncAccountBinding(kind: kind, account: kind == .oneDrive ? "drive-\(owner)" : "id-\(owner)")
  }
}

/// One process of one device: `restarted()` is the next one, on the same keychain and directory.
struct SignInDevice {
  let server: FakeSignIn
  let stores: SyncSecureStores
  let directory: TemporaryDirectory
  let access: SyncDriveAccess

  init(server: FakeSignIn = FakeSignIn(), stores: SyncSecureStores? = nil, directory: TemporaryDirectory? = nil) throws {
    self.server = server
    self.stores = stores ?? RuntimeFixture.stores(InMemoryKeychain().device("phone"))
    self.directory = try directory ?? TemporaryDirectory()
    access = SyncDriveAccess(registrations: try SignInFixture.registrations(), stores: self.stores, directory: self.directory.url, transport: server)
  }

  func restarted() throws -> SignInDevice {
    try SignInDevice(server: server, stores: stores, directory: directory)
  }

  @discardableResult
  func signIn(_ kind: SyncProviderKind, as owner: String, expecting: SyncAccountBinding? = nil) async throws -> StorageAccount {
    let request = try access.beginSignIn(kind)
    return try await access.finishSignIn(request, callback: try FakeSignIn.callback(request, owner: owner), expecting: expecting)
  }

  func account(_ kind: SyncProviderKind) throws -> SyncAccountStatus {
    access.account(for: try SignInFixture.settings(kind))
  }

  func files() throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: directory.url.path(percentEncoded: false)).sorted()
  }
}
