import Foundation
import ShadowKeychain
import ShadowNetworking
import ShadowSync
import ShadowTestSupport
import Synchronization

@testable import ShadowSyncRuntime

/// Microsoft's and Google's sign-in and the account calls of both drives, for any owner: a code "code-ada" signs in as "ada". Refresh tokens rotate, so one works once.
final class FakeSignIn: HTTPTransport {
  struct Recorded: Sendable {
    let url: URL
    let authorization: String?
    let form: String
  }

  private struct State {
    var issued = 0
    var access: [String: String] = [:]
    var refresh: [String: String] = [:]
    var requests: [Recorded] = []
    var failure: URLError.Code?
    var refusesAccount = false
  }

  private let state = Mutex(State())

  var requests: [Recorded] { state.withLock { $0.requests } }

  func fail(with code: URLError.Code?) {
    state.withLock { $0.failure = code }
  }

  func refuseAccount(_ refuses: Bool) {
    state.withLock { $0.refusesAccount = refuses }
  }

  func expireAccessTokens() {
    state.withLock { $0.access = [:] }
  }

  static func callback(_ request: SyncSignInRequest, owner: String) throws -> URL {
    let query = URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems ?? []
    guard let state = query.first(where: { $0.name == "state" })?.value, let redirect = query.first(where: { $0.name == "redirect_uri" })?.value,
      let url = URL(string: "\(redirect)?code=code-\(owner)&state=\(state)")
    else { throw RuntimeFixtureFailure("the sign-in address names no state or redirect") }
    return url
  }

  func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    guard let url = request.url else { throw URLError(.badURL) }
    let recorded = Recorded(url: url, authorization: request.value(forHTTPHeaderField: "Authorization"), form: String(decoding: request.httpBody ?? Data(), as: UTF8.self))
    let answer = try state.withLock { state throws(URLError) in
      state.requests.append(recorded)
      if let failure = state.failure { throw URLError(failure) }
      return url.path().hasSuffix("/token") ? Self.token(recorded.form, &state) : Self.api(recorded, state)
    }
    guard let response = HTTPURLResponse(url: url, statusCode: answer.status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"]) else {
      throw URLError(.badURL)
    }
    return (Data(answer.body.utf8), response)
  }

  private static func token(_ form: String, _ state: inout State) -> (status: Int, body: String) {
    let fields = Dictionary(
      form.split(separator: "&").map { pair in
        let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
        return (parts[0], parts.count > 1 ? parts[1] : "")
      }, uniquingKeysWith: { first, _ in first })
    let owner: String?
    switch fields["grant_type"] {
    case "authorization_code": owner = fields["code"].map { String($0.dropFirst("code-".count)) }
    case "refresh_token": owner = fields["refresh_token"].flatMap { state.refresh.removeValue(forKey: $0) }
    default: owner = nil
    }
    guard let owner else { return (400, #"{"error":"invalid_grant"}"#) }
    state.issued += 1
    let (access, refresh) = ("access-\(owner)-\(state.issued)", "refresh-\(owner)-\(state.issued)")
    state.access[access] = owner
    state.refresh[refresh] = owner
    return (200, #"{"access_token":"\#(access)","token_type":"Bearer","expires_in":3600,"refresh_token":"\#(refresh)"}"#)
  }

  private static func api(_ request: Recorded, _ state: State) -> (status: Int, body: String) {
    guard let owner = request.authorization.flatMap({ state.access[String($0.dropFirst("Bearer ".count))] }) else { return (401, "{}") }
    switch request.url.path() {
    case "/v1.0/me/drive/special/approot":
      return state.refusesAccount
        ? (503, "{}") : (200, #"{"id":"approot","parentReference":{"driveId":"drive-\#(owner)"},"createdBy":{"user":{"displayName":"\#(owner)"}}}"#)
    case "/drive/v3/about":
      return state.refusesAccount ? (503, "{}") : (200, #"{"user":{"permissionId":"id-\#(owner)","emailAddress":"\#(owner)@example.com"}}"#)
    case "/drive/v3/files": return (200, #"{"files":[],"incompleteSearch":false}"#)
    case "/drive/v3/changes/startPageToken": return (200, #"{"startPageToken":"1"}"#)
    case "/drive/v3/changes": return (200, #"{"changes":[],"newStartPageToken":"1"}"#)
    default: return (404, #"{"error":{"code":"itemNotFound"}}"#)
    }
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
