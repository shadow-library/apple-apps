import Foundation
import ShadowNetworking
import Synchronization

/// The one live `OAuthSession` of each provider kind and client id, shared by the sign-in and by the provider: refresh tokens rotate, so a second session would be signed out
/// by the first one's refresh. Make one registry per process.
///
/// A session belongs to one account for good. Signing in as another empties it, so a provider still at work for the first account fails as signed out instead of reading and
/// writing the second one's files, and works again once the first account signs in again.
public final class SyncOAuthSessions: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
  private struct Key: Hashable {
    let kind: SyncProviderKind
    let clientID: String
    let account: SyncAccountBinding
  }

  private let stores: SyncSecureStores
  private let transport: any HTTPTransport
  private let sessions = Mutex<[Key: OAuthSession]>([:])

  /// `transport` must not follow redirects.
  public init(stores: SyncSecureStores, transport: any HTTPTransport = URLSessionTransport()) {
    self.stores = stores
    self.transport = transport
  }

  /// `account` is the one the saved tokens belong to; `configuration` beyond its client id counts only when the session is made.
  public func session(kind: SyncProviderKind, configuration: OAuthClientConfiguration, account: SyncAccountBinding) -> OAuthSession {
    let made = OAuthSession(client: OAuthClient(configuration: configuration, transport: transport), store: stores.oauthTokens(kind: kind, clientID: configuration.clientID))
    return sessions.withLock { sessions in
      let key = Key(kind: kind, clientID: configuration.clientID, account: account)
      if let session = sessions[key] { return session }
      sessions[key] = made
      return made
    }
  }

  /// Ends every other account's session of the same client first, so none of them can save its tokens over the new ones.
  public func signIn(as account: SyncAccountBinding, with tokens: OAuthTokens, kind: SyncProviderKind, configuration: OAuthClientConfiguration) async throws(OAuthError) {
    let session = session(kind: kind, configuration: configuration, account: account)
    try await end(sessions(kind, configuration.clientID).filter { $0 !== session })
    try await session.signIn(with: tokens)
  }

  /// Forgets the tokens here and in the keychain, whichever account they belong to.
  public func signOut(kind: SyncProviderKind, configuration: OAuthClientConfiguration) async throws(OAuthError) {
    try await end(sessions(kind, configuration.clientID))
    try await stores.oauthTokens(kind: kind, clientID: configuration.clientID).clear()
  }

  private func sessions(_ kind: SyncProviderKind, _ clientID: String) -> [OAuthSession] {
    sessions.withLock { sessions in sessions.filter { $0.key.kind == kind && $0.key.clientID == clientID }.map(\.value) }
  }

  /// Every session forgets its tokens even when the keychain refuses to.
  private func end(_ ended: [OAuthSession]) async throws(OAuthError) {
    var failure: OAuthError?
    for session in ended {
      do {
        try await session.signOut()
      } catch {
        failure = error
      }
    }
    if let failure { throw failure }
  }

  public var description: String { "SyncOAuthSessions" }

  public var debugDescription: String { description }

  public var customMirror: Mirror { Mirror(self, children: [], displayStyle: .class) }
}
