import Foundation

nonisolated enum NavigationAccessibilityID {
  static let toolbarLog = "memoir.navigation.toolbar.log"
  static let logSheet = "memoir.navigation.log-sheet.content"
  static let logSheetCancel = "memoir.navigation.log-sheet.cancel"
  static let logSheetPresetsRelogNote = "memoir.navigation.log-sheet.presets-relog-note"
  static let logSheetPresetsFailure = "memoir.navigation.log-sheet.presets-failure"

  static func tab(_ key: String) -> String { "memoir.navigation.tab.row.\(SharedAccessibilityID.slug(key))" }
  static func sidebarRow(_ key: String) -> String { "memoir.navigation.sidebar.row.\(SharedAccessibilityID.slug(key))" }
  static func reflectHubRow(_ key: String) -> String { "memoir.navigation.reflect-hub.row.\(SharedAccessibilityID.slug(key))" }
  static func toolbarLink(_ key: String) -> String { "memoir.navigation.toolbar.link.row.\(SharedAccessibilityID.slug(key))" }
  static func logSheetChoice(_ key: String) -> String { "memoir.navigation.log-sheet.row.\(SharedAccessibilityID.slug(key))" }
  static func logSheetPreset(_ key: String) -> String { "memoir.navigation.log-sheet.preset.row.\(SharedAccessibilityID.slug(key))" }

  static let fixed: [String] = [
    toolbarLog, logSheet, logSheetCancel, logSheetPresetsRelogNote, logSheetPresetsFailure,
  ]
}
