import Foundation

nonisolated enum NavigationAccessibilityID {
  static let quickAddExpense = "accrue.navigation.quick-add.expense"
  static let quickAddRelogNote = "accrue.navigation.quick-add.relog-note"
  static let quickAddFailure = "accrue.navigation.quick-add.failure"

  static func tab(_ key: String) -> String { "accrue.navigation.tab.row.\(SharedAccessibilityID.slug(key))" }
  static func sidebarRow(_ key: String) -> String { "accrue.navigation.sidebar.row.\(SharedAccessibilityID.slug(key))" }
  static func toolbarLink(_ key: String) -> String { "accrue.navigation.toolbar.link.row.\(SharedAccessibilityID.slug(key))" }
  static func quickAddPreset(_ key: String) -> String { "accrue.navigation.quick-add.preset.row.\(SharedAccessibilityID.slug(key))" }

  static let fixed: [String] = [quickAddExpense, quickAddRelogNote, quickAddFailure]
}
