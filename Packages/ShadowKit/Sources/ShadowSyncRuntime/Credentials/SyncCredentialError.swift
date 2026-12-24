import Foundation
import ShadowCore
import ShadowKeychain

public enum SyncCredentialError: ShadowError, Equatable {
  case deviceLocked
  case keychainUnavailable
  case keychain(String)
  case unreadable

  init(_ error: SecureStoreError) {
    if error.isInteractionNotAllowed {
      self = .deviceLocked
    } else {
      self = error.isMissingEntitlement ? .keychainUnavailable : .keychain(error.reason)
    }
  }

  public var code: String {
    switch self {
    case .deviceLocked: "sync-credentials.device-locked"
    case .keychainUnavailable: "sync-credentials.keychain-unavailable"
    case .keychain: "sync-credentials.keychain"
    case .unreadable: "sync-credentials.unreadable"
    }
  }

  public var errorDescription: String? {
    switch self {
    case .deviceLocked: "The credentials cannot be read until the device has been unlocked."
    case .keychainUnavailable: "The keychain refuses this build, which carries no application identifier, so the credentials cannot be kept."
    case .keychain(let reason): "The keychain could not be read or written (\(reason))."
    case .unreadable: "The stored credentials are unreadable; enter them again."
    }
  }
}
