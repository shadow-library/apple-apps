import Foundation

nonisolated enum AppAccessibilityID {
  static let tabs = "reader.app.root.tabs"
  static let sidebar = "reader.app.root.sidebar"
  static let detailPlaceholder = "reader.app.root.detail-placeholder"
  static let vaultOpening = "reader.app.vault.opening"
  static let vaultFailure = "reader.app.vault.failure"
  static let vaultFailureCode = "reader.app.vault.failure-code"
  static let vaultFailureTryAgain = "reader.app.vault.failure-try-again"
  static let vaultLocked = "reader.app.vault.locked"
  static let vaultLockedTryAgain = "reader.app.vault.locked-try-again"
  static let syncOff = "reader.app.sync.off"
  static let syncTurnOn = "reader.app.sync.turn-on"

  /// `ReaderSection`'s raw values, which flows cannot import.
  static let sectionKeys = ["library", "updates", "browse", "search", "settings"]
  static let tabKeys = ["library", "browse", "search", "settings"]

  static func tab(_ key: String) -> String { "reader.app.root.tab.row.\(key)" }

  static func sidebarRow(_ key: String) -> String { "reader.app.root.sidebar.row.\(key)" }

  static let fixed: [String] =
    [
      tabs, sidebar, detailPlaceholder, vaultOpening, vaultFailure, vaultFailureCode, vaultFailureTryAgain, vaultLocked, vaultLockedTryAgain, syncOff, syncTurnOn,
    ] + tabKeys.map(tab) + sectionKeys.map(sidebarRow)
}
