import Foundation
import ShadowKeychain
import ShadowNetworking
import ShadowSync
import ShadowSyncGoogleDrive
import ShadowSyncOneDrive
import ShadowTestSupport
import Testing

@testable import ShadowSyncRuntime

@Suite("SyncDriveAccess", TestTimeLimit.standard)
struct SyncDriveAccessTests {
  private static func signInError(_ body: () async throws -> Void) async throws -> SyncSignInError {
    try await #require(throws: SyncSignInError.self) { try await body() }
  }

  @Test("should sign in, name the account from then on without a request, and still do so offline after a relaunch", arguments: SignInFixture.kinds)
  func signsIn(_ kind: SyncProviderKind) async throws {
    let device = try SignInDevice()
    #expect(try device.account(kind) == .noAccount)
    #expect(try device.access.signedInAccount(kind) == nil)

    let account = try await device.signIn(kind, as: "ada")

    #expect(account.label == (kind == .oneDrive ? "ada" : "ada@example.com"))
    let asked = device.server.requests.count
    let relaunched = try device.restarted()
    device.server.fail(with: .notConnectedToInternet)
    for current in [device, relaunched] {
      #expect(try current.account(kind) == .available(SignInFixture.binding(kind, "ada")))
      #expect(try current.access.signedInAccount(kind) == account)
    }
    #expect(device.server.requests.count == asked)
    let other = try #require(SignInFixture.kinds.first { $0 != kind })
    #expect(try device.account(other) == .noAccount)
  }

  @Test("should show the system the authorization address and the scheme of this build's redirect address")
  func beginsSignIn() throws {
    let device = try SignInDevice()
    let microsoft = try device.access.beginSignIn(.oneDrive)
    let google = try device.access.beginSignIn(.googleDrive)

    #expect(microsoft.url.host() == "login.microsoftonline.com" && microsoft.callbackScheme == "msauth.com.shadow.apps.test")
    #expect(google.url.host() == "accounts.google.com" && google.callbackScheme == "com.googleusercontent.apps.1234-abcd")
    #expect(throws: SyncSignInError.notRegistered(.iCloud)) { try device.access.beginSignIn(.iCloud) }
    let unregistered = SyncDriveAccess(registrations: .none, stores: device.stores, directory: device.directory.url, transport: device.server)
    #expect(throws: SyncSignInError.notRegistered(.oneDrive)) { try unregistered.beginSignIn(.oneDrive) }
  }

  @Test("should give the provider the session the sign-in filled, so one refresh serves both", arguments: SignInFixture.kinds)
  func sharesTheSession(_ kind: SyncProviderKind) async throws {
    let device = try SignInDevice()
    try await device.signIn(kind, as: "ada")
    let provider = try device.access.provider(for: try SignInFixture.settings(kind))
    device.server.expireAccessTokens()

    for _ in 0..<2 { await #expect(throws: StorageError.notFound(VaultPath.hint)) { try await provider.get(VaultPath.hint) } }

    #expect(device.server.requests.count(where: { $0.form.contains("grant_type=refresh_token") }) == 1)
    #expect(device.server.requests.last?.authorization == "Bearer access-ada-2")
    let relaunched = try device.restarted().access.provider(for: try SignInFixture.settings(kind))
    await #expect(throws: StorageError.notFound(VaultPath.hint)) { try await relaunched.get(VaultPath.hint) }
    #expect(device.server.requests.last?.authorization == "Bearer access-ada-2")
  }

  @Test("should refuse a provider without a sign-in, for a location of another client id and for a kind that is no drive")
  func refusesProviders() async throws {
    let device = try SignInDevice()
    let foreign = try SyncProviderRegistrations(
      oneDriveClientID: "7c9e6679-7425-40de-944b-e07fc1f90ae7", oneDriveRedirectURI: "com.shadow.apps.other://auth", googleDriveClientID: "99-zz.apps.googleusercontent.com")

    for kind in SignInFixture.kinds {
      #expect(throws: StorageError.unauthenticated) { try device.access.provider(for: try SignInFixture.settings(kind)) }
      try await device.signIn(kind, as: "ada")
      let settings = try #require(foreign.settings(for: kind, vaultFolder: SignInFixture.folder))
      #expect(throws: StorageError.unavailable("This build is registered under another client id with \(kind.rawValue).")) { try device.access.provider(for: settings) }
      #expect(device.access.account(for: settings) == .noAccount)
    }
    #expect(throws: StorageError.unavailable("iCloud is not a drive to sign in to.")) { try device.access.provider(for: RuntimeFixture.iCloud) }
  }

  @Test("should refuse another account than the location's and keep the one signed in", arguments: SignInFixture.kinds)
  func refusesOtherAccount(_ kind: SyncProviderKind) async throws {
    let device = try SignInDevice()
    try await device.signIn(kind, as: "ada")

    #expect(try await Self.signInError { try await device.signIn(kind, as: "bob", expecting: SignInFixture.binding(kind, "ada")) } == .otherAccount)

    #expect(try device.account(kind) == .available(SignInFixture.binding(kind, "ada")))
    let provider = try device.access.provider(for: try SignInFixture.settings(kind))
    await #expect(throws: StorageError.notFound(VaultPath.hint)) { try await provider.get(VaultPath.hint) }
    #expect(device.server.requests.last?.authorization?.hasPrefix("Bearer access-ada-") == true)
    try await device.signIn(kind, as: "ada", expecting: SignInFixture.binding(kind, "ada"))
  }

  @Test("should change nothing when the sign-in is cancelled, answers another request or cannot reach the drive")
  func keepsAccountOnFailure() async throws {
    let device = try SignInDevice()
    try await device.signIn(.googleDrive, as: "ada")
    let request = try device.access.beginSignIn(.googleDrive)
    let denied = try #require(URL(string: FakeSignIn.callback(request, owner: "bob").absoluteString.replacingOccurrences(of: "code=code-bob", with: "error=access_denied")))
    let other = try FakeSignIn.callback(try device.access.beginSignIn(.googleDrive), owner: "bob")

    #expect(try await Self.signInError { try await device.access.finishSignIn(request, callback: denied) } == .oauth(.accessDenied(description: nil)))
    #expect(try await Self.signInError { try await device.access.finishSignIn(request, callback: other) } == .oauth(.stateMismatch))
    device.server.refuseAccount(true)
    let refused = try await Self.signInError { try await device.signIn(.googleDrive, as: "bob") }
    #expect(refused == .storage(.unavailable("Google Drive responded with status 503.")))
    device.server.refuseAccount(false)
    device.server.fail(with: .notConnectedToInternet)
    #expect(try await Self.signInError { try await device.signIn(.googleDrive, as: "bob") } == .oauth(.transport(URLError(.notConnectedToInternet))))

    #expect(try device.account(.googleDrive) == .available(SignInFixture.binding(.googleDrive, "ada")))
  }

  @Test("should fail a provider at work for the account before, and never let it reach the new account's files", arguments: SignInFixture.kinds)
  func endsProviderOfOtherAccount(_ kind: SyncProviderKind) async throws {
    let device = try SignInDevice()
    let settings = try SignInFixture.settings(kind)
    try await device.signIn(kind, as: "ada")
    let adas = try device.access.provider(for: settings)

    try await device.signIn(kind, as: "bob")

    let asked = device.server.requests.count
    await #expect(throws: StorageError.unauthenticated) { try await adas.get(VaultPath.hint) }
    #expect(device.server.requests.count == asked)
    let bobs = try device.access.provider(for: settings)
    await #expect(throws: StorageError.notFound(VaultPath.hint)) { try await bobs.get(VaultPath.hint) }
    #expect(device.server.requests.last?.authorization?.hasPrefix("Bearer access-bob-") == true)
    try await device.signIn(kind, as: "ada")
    await #expect(throws: StorageError.notFound(VaultPath.hint)) { try await adas.get(VaultPath.hint) }
  }

  @Test("should sign out of one drive here, forgetting the account, the tokens and the index", arguments: SignInFixture.kinds)
  func signsOut(_ kind: SyncProviderKind) async throws {
    let device = try SignInDevice()
    let settings = try SignInFixture.settings(kind)
    for kind in SignInFixture.kinds { try await device.signIn(kind, as: "ada") }
    let provider = try device.access.provider(for: settings)
    let index = SyncDriveIndex(directory: device.directory.url)
    for kind in SignInFixture.kinds { try Data().write(to: index.url(kind: kind, account: SignInFixture.binding(kind, "ada"), folder: "Vault")) }

    try await device.access.signOut(kind)

    #expect(try device.account(kind) == .noAccount)
    await #expect(throws: StorageError.unauthenticated) { try await provider.get(VaultPath.hint) }
    #expect(throws: StorageError.unauthenticated) { try device.access.provider(for: settings) }
    let other = try #require(SignInFixture.kinds.first { $0 != kind })
    #expect(try device.files() == [index.url(kind: other, account: SignInFixture.binding(other, "ada"), folder: "Vault").lastPathComponent])
    #expect(try device.account(other) == .available(SignInFixture.binding(other, "ada")))
    #expect(try device.stores.tokens.allKeys().count == 2)
    #expect(try await Self.signInError { try await device.access.signOut(.s3) } == .notRegistered(.s3))
  }

  @Test("should keep the index of the account and folder in use and delete every other one of that drive", arguments: SignInFixture.kinds)
  func resetsTheIndex(_ kind: SyncProviderKind) async throws {
    let device = try SignInDevice()
    let index = SyncDriveIndex(directory: device.directory.url)
    let ada = index.url(kind: kind, account: SignInFixture.binding(kind, "ada"), folder: "Vault")
    let bob = index.url(kind: kind, account: SignInFixture.binding(kind, "bob"), folder: "Vault")
    let elsewhere = index.url(kind: kind, account: SignInFixture.binding(kind, "ada"), folder: "Other")
    #expect(Set([ada, bob, elsewhere]).count == 3)
    for url in [ada, bob, elsewhere, device.directory.url.appending(path: "location.json")] { try Data().write(to: url) }
    try await device.signIn(kind, as: "ada")

    _ = try device.access.provider(for: try SignInFixture.settings(kind))
    #expect(try device.files() == [ada.lastPathComponent, "location.json"].sorted())
    try await device.signIn(kind, as: "bob")
    _ = try device.access.provider(for: try SignInFixture.settings(kind))
    #expect(try device.files() == ["location.json"])
  }

  @Test("should save a provider's index under the account and folder it is for")
  func savesTheIndex() async throws {
    let device = try SignInDevice()
    try await device.signIn(.googleDrive, as: "ada")
    let provider = try device.access.provider(for: try SignInFixture.settings(.googleDrive))

    _ = try await provider.list(prefix: "", after: nil)

    let url = SyncDriveIndex(directory: device.directory.url).url(kind: .googleDrive, account: SignInFixture.binding(.googleDrive, "ada"), folder: "Vault")
    #expect(try device.files() == [url.lastPathComponent])
  }

  @Test("should never leave one account's tokens under another's name when the keychain fails at any step", arguments: SignInFixture.kinds)
  func survivesKeychainFailures(_ kind: SyncProviderKind) async throws {
    var completed = false
    for step in 0..<16 where !completed {
      let tokens = FailingSecureStore()
      let device = try SignInDevice(
        stores: SyncSecureStores(ring: InMemorySecureStore(), credentials: InMemorySecureStore(), marker: InMemorySecureStore(), tokens: tokens))
      try await device.signIn(kind, as: "ada")
      tokens.fail(atWrite: step)

      let failure: SyncSignInError?
      do {
        try await device.signIn(kind, as: "bob")
        failure = nil
      } catch let error as SyncSignInError {
        failure = error
      }
      _ = tokens.heal()

      completed = failure == nil
      let relaunched = try device.restarted()
      switch try relaunched.account(kind) {
      case .available(let account):
        let owner = account == SignInFixture.binding(kind, "bob") ? "bob" : "ada"
        #expect(account == SignInFixture.binding(kind, owner))
        let provider = try relaunched.access.provider(for: try SignInFixture.settings(kind))
        await #expect(throws: StorageError.notFound(VaultPath.hint)) { try await provider.get(VaultPath.hint) }
        #expect(device.server.requests.last?.authorization?.hasPrefix("Bearer access-\(owner)-") == true, "step \(step)")
      case .noAccount: #expect(!completed, "step \(step)")
      case .temporarilyUnavailable: Issue.record("the keychain answers again")
      }
      try await relaunched.signIn(kind, as: "bob")
      #expect(try relaunched.account(kind) == .available(SignInFixture.binding(kind, "bob")))
    }
    #expect(completed)
  }

  @Test("should leave nobody signed in when a sign-out fails half-way, and finish it when asked again")
  func survivesSignOutFailure() async throws {
    let tokens = FailingSecureStore()
    let device = try SignInDevice(stores: SyncSecureStores(ring: InMemorySecureStore(), credentials: InMemorySecureStore(), marker: InMemorySecureStore(), tokens: tokens))
    try await device.signIn(.oneDrive, as: "ada")
    tokens.fail(atWrite: 1)

    guard case .oauth(.tokenStorage) = try await Self.signInError({ try await device.access.signOut(.oneDrive) }) else {
      Issue.record("the keychain refused the tokens")
      return
    }
    #expect(try device.restarted().account(.oneDrive) == .noAccount)
    _ = tokens.heal()
    try await device.restarted().access.signOut(.oneDrive)
    #expect(try tokens.allKeys().isEmpty)
  }

  @Test("should ask again later while the keychain is locked, and for a new sign-in when the record cannot be read")
  func readsTheKeychain() async throws {
    let locked = try SignInDevice(stores: SyncSecureStores(ring: LockedSecureStore(), credentials: LockedSecureStore(), marker: LockedSecureStore(), tokens: LockedSecureStore()))
    #expect(try locked.account(.oneDrive) == .temporarilyUnavailable)
    #expect(throws: StorageError.unavailable("The account signed in cannot be read (sync-credentials.device-locked).")) {
      try locked.access.provider(for: try SignInFixture.settings(.oneDrive))
    }

    let device = try SignInDevice()
    try await device.signIn(.oneDrive, as: "ada")
    try device.stores.tokens.setData(Data("?".utf8), forKey: SyncAccountStore.itemName(kind: .oneDrive, clientID: SignInFixture.microsoftID))
    #expect(try device.account(.oneDrive) == .noAccount)
    #expect(throws: StorageError.unauthenticated) { try device.access.provider(for: try SignInFixture.settings(.oneDrive)) }
    try await device.signIn(.oneDrive, as: "ada")
    #expect(try device.account(.oneDrive) == .available(SignInFixture.binding(.oneDrive, "ada")))
  }

  @Test("should show no account, code or token in any description")
  func redacts() async throws {
    let device = try SignInDevice()
    let request = try device.access.beginSignIn(.googleDrive)
    let state = try #require(URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "state" }?.value)
    let account = try await device.signIn(.googleDrive, as: "ada")

    for subject in [request as Any, account, device.access.sessions, device.stores.accounts, SyncSignInError.otherAccount] {
      var dumped = ""
      dump(subject, to: &dumped)
      let text = String(describing: subject) + String(reflecting: subject) + dumped
      #expect(!text.contains("ada") && !text.contains(state), "\(text)")
    }
  }
}
