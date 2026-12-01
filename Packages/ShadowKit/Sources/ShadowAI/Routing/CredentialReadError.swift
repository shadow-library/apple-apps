import Foundation
import ShadowCore

/// Why a stored key could not be read, so a caller says so instead of asking for a key the owner already saved.
public enum CredentialReadError: ShadowError, Equatable {
  /// The keychain refuses this build (`errSecMissingEntitlement`, a build signed without a team).
  case keychainUnavailable
  /// The device has not been unlocked since it started (`errSecInteractionNotAllowed`).
  case deviceLocked
  /// A value is stored but it is not a key that can be sent.
  case malformed
  case unreadable(code: String)

  public var code: String {
    switch self {
    case .keychainUnavailable: "credential.keychain_unavailable"
    case .deviceLocked: "credential.device_locked"
    case .malformed: "credential.malformed"
    case .unreadable: "credential.unreadable"
    }
  }

  public var errorDescription: String? {
    switch self {
    case .keychainUnavailable: "The keychain refuses this build, so no key can be read."
    case .deviceLocked: "The device has not been unlocked since it started, so the key cannot be read yet."
    case .malformed: "The stored key is not a key that can be sent."
    case .unreadable(let code): "The stored key could not be read (\(code))."
    }
  }
}
