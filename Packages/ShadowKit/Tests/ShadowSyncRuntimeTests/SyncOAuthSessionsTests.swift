import Foundation
import ShadowNetworking
import ShadowSync
import ShadowTestSupport
import Testing

@testable import ShadowSyncRuntime

@Suite("SyncOAuthSessions", TestTimeLimit.quick)
struct SyncOAuthSessionsTests {
  private static func configuration(_ kind: SyncProviderKind) throws -> OAuthClientConfiguration {
    try #require(try SignInFixture.registrations().client(for: kind))
  }

  private static func tokens(_ owner: String) -> OAuthTokens {
    OAuthTokens(accessToken: "access-\(owner)", issuedAt: Date(), expiresAt: Date(timeIntervalSinceNow: 3600), refreshToken: "refresh-\(owner)", scopes: [])
  }

  @Test("should hand out one session per kind, client id and account, however many ask at once")
  func sharesOneSession() async throws {
    let sessions = SyncOAuthSessions(stores: RuntimeFixture.stores(InMemoryKeychain().device("phone")), transport: FakeSignIn())
    let (configuration, ada) = (try Self.configuration(.oneDrive), SignInFixture.binding(.oneDrive, "ada"))

    let made = await withTaskGroup(of: ObjectIdentifier.self) { group in
      for _ in 0..<32 { group.addTask { ObjectIdentifier(sessions.session(kind: .oneDrive, configuration: configuration, account: ada)) } }
      return await group.reduce(into: Set()) { $0.insert($1) }
    }

    #expect(made.count == 1)
    let same = sessions.session(kind: .oneDrive, configuration: configuration, account: ada)
    #expect(made == [ObjectIdentifier(same)])
    #expect(sessions.session(kind: .googleDrive, configuration: try Self.configuration(.googleDrive), account: ada) !== same)
    #expect(sessions.session(kind: .oneDrive, configuration: configuration, account: SignInFixture.binding(.oneDrive, "bob")) !== same)
  }

  @Test("should end the session of the account before it, which never sees the next account's tokens and works again with its own")
  func endsOtherAccounts() async throws {
    let stores = RuntimeFixture.stores(InMemoryKeychain().device("phone"))
    let sessions = SyncOAuthSessions(stores: stores, transport: FakeSignIn())
    let configuration = try Self.configuration(.googleDrive)
    let (ada, bob) = (SignInFixture.binding(.googleDrive, "ada"), SignInFixture.binding(.googleDrive, "bob"))
    try await sessions.signIn(as: ada, with: Self.tokens("ada"), kind: .googleDrive, configuration: configuration)
    let adas = sessions.session(kind: .googleDrive, configuration: configuration, account: ada)
    #expect(try await adas.accessToken().value == "access-ada")

    try await sessions.signIn(as: bob, with: Self.tokens("bob"), kind: .googleDrive, configuration: configuration)

    await #expect(throws: OAuthError.notSignedIn) { try await adas.accessToken() }
    #expect(try await sessions.session(kind: .googleDrive, configuration: configuration, account: bob).accessToken().value == "access-bob")
    #expect(try await stores.oauthTokens(kind: .googleDrive, clientID: configuration.clientID).load()?.accessToken == "access-bob")

    try await sessions.signIn(as: ada, with: Self.tokens("ada"), kind: .googleDrive, configuration: configuration)
    #expect(try await adas.accessToken().value == "access-ada")
  }

  @Test("should forget the tokens of one client on sign-out, in memory and in the keychain, and leave the other drive signed in")
  func signsOut() async throws {
    let stores = RuntimeFixture.stores(InMemoryKeychain().device("phone"))
    let sessions = SyncOAuthSessions(stores: stores, transport: FakeSignIn())
    for kind in SignInFixture.kinds {
      try await sessions.signIn(as: SignInFixture.binding(kind, "ada"), with: Self.tokens("ada"), kind: kind, configuration: try Self.configuration(kind))
    }
    let (oneDrive, google) = (try Self.configuration(.oneDrive), try Self.configuration(.googleDrive))
    let session = sessions.session(kind: .oneDrive, configuration: oneDrive, account: SignInFixture.binding(.oneDrive, "ada"))

    try await sessions.signOut(kind: .oneDrive, configuration: oneDrive)

    await #expect(throws: OAuthError.notSignedIn) { try await session.accessToken() }
    #expect(try await stores.oauthTokens(kind: .oneDrive, clientID: oneDrive.clientID).load() == nil)
    #expect(try await stores.oauthTokens(kind: .googleDrive, clientID: google.clientID).load() != nil)
  }

  @Test("should clear tokens an earlier launch saved that no session has read yet")
  func signsOutUnread() async throws {
    let stores = RuntimeFixture.stores(InMemoryKeychain().device("phone"))
    let configuration = try Self.configuration(.oneDrive)
    let tokens = stores.oauthTokens(kind: .oneDrive, clientID: configuration.clientID)
    try await tokens.save(Self.tokens("ada"))

    try await SyncOAuthSessions(stores: stores, transport: FakeSignIn()).signOut(kind: .oneDrive, configuration: configuration)

    #expect(try await tokens.load() == nil)
  }
}
