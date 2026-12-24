import Foundation
import ShadowCore

/// Never carries the value that was refused, since what was put in a client id's place may be a secret.
public enum SyncRegistrationError: ShadowError, Equatable {
  case invalidClientID(SyncProviderKind)
  case invalidRedirect(SyncProviderKind)

  public var code: String {
    switch self {
    case .invalidClientID: "sync-registration.client-id"
    case .invalidRedirect: "sync-registration.redirect"
    }
  }

  public var errorDescription: String? {
    switch self {
    case .invalidClientID(let kind): "The client id this build was given for \(kind.rawValue) is not one."
    case .invalidRedirect(let kind): "The redirect address this build was given for \(kind.rawValue) is not one of its own."
    }
  }
}
