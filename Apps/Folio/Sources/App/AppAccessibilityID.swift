import Foundation

nonisolated enum AppAccessibilityID {
  static let sidebar = "folio.app.root.sidebar"
  static let failureOK = "folio.app.root.failure-ok"
  static let vaultOpening = "folio.app.vault.opening"
  static let vaultFailure = "folio.app.vault.failure"
  static let vaultFailureCode = "folio.app.vault.failure-code"
  static let vaultFailureTryAgain = "folio.app.vault.failure-try-again"
  static let vaultLocked = "folio.app.vault.locked"
  static let vaultLockedTryAgain = "folio.app.vault.locked-try-again"

  /// `FolioTab`'s raw values, which flows cannot import.
  static let tabKeys = ["workspace", "search", "templates", "settings"]

  static func tab(_ key: String) -> String { "folio.app.root.tab.row.\(key)" }

  static let fixed: [String] =
    [sidebar, failureOK, vaultOpening, vaultFailure, vaultFailureCode, vaultFailureTryAgain, vaultLocked, vaultLockedTryAgain] + tabKeys.map(tab)
}
