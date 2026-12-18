import Foundation
import ShadowAppShell
import ShadowCore

nonisolated enum AccrueVaultOpenError: ShadowError, Equatable {
  case locationUnavailable(String)
  case openFailed(String)

  var code: String {
    switch self {
    case .locationUnavailable: "accrue_vault.location_unavailable"
    case .openFailed: "accrue_vault.open_failed"
    }
  }

  var errorDescription: String? {
    switch self {
    case .locationUnavailable(let reason), .openFailed(let reason): reason
    }
  }
}

extension AccrueVaultOpenError {
  var vaultOpenError: VaultOpenError {
    switch self {
    case .locationUnavailable(let reason): .locationUnavailable(reason)
    case .openFailed: .openFailed(localizedDescription)
    }
  }
}
