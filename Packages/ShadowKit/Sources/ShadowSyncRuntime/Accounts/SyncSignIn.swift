import Foundation
import ShadowCore
import ShadowNetworking
import ShadowSync

/// One sign-in to show in the system's web sign-in sheet; it is good for one callback and lost with the process.
public struct SyncSignInRequest: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
  public let kind: SyncProviderKind
  public let url: URL
  /// The scheme of the redirect address, for `ASWebAuthenticationSession.Callback.customScheme`; nothing registers it with the system.
  public let callbackScheme: String
  let client: OAuthClient
  let pending: OAuthPendingAuthorization

  public var description: String { "SyncSignInRequest(\(kind.rawValue))" }

  public var debugDescription: String { description }

  public var customMirror: Mirror { Mirror(self, children: ["kind": kind], displayStyle: .struct) }
}

public enum SyncSignInError: ShadowError, Equatable {
  /// This build has no registration for the kind, or the kind takes no sign-in.
  case notRegistered(SyncProviderKind)
  /// Another account than the location's signed in; nothing changed.
  case otherAccount
  case oauth(OAuthError)
  case storage(StorageError)
  case credentials(SyncCredentialError)

  public var code: String {
    switch self {
    case .notRegistered: "sync-sign-in.not-registered"
    case .otherAccount: "sync-sign-in.other-account"
    case .oauth(let error): error.code
    case .storage(let error): error.code
    case .credentials(let error): error.code
    }
  }

  public var errorDescription: String? {
    switch self {
    case .notRegistered(let kind): "This build cannot sign in to \(kind.rawValue)."
    case .otherAccount: "That is another account than the one this location uses."
    case .oauth(let error): error.errorDescription
    case .storage(let error): error.errorDescription
    case .credentials(let error): error.errorDescription
    }
  }
}

/// Keeps the tokens of a sign-in until its account is known, a refresh on the way included.
actor PendingTokenStore: OAuthTokenStore {
  private(set) var tokens: OAuthTokens?

  init(_ tokens: OAuthTokens) {
    self.tokens = tokens
  }

  func load() -> OAuthTokens? {
    tokens
  }

  func save(_ tokens: OAuthTokens) {
    self.tokens = tokens
  }

  func clear() {
    tokens = nil
  }
}
