import Foundation

nonisolated enum NavigationAccessibilityID {
  static let logHubFooter = "memoir.navigation.log-hub.footer"

  static func tab(_ key: String) -> String { "memoir.navigation.tab.row.\(SharedAccessibilityID.slug(key))" }
  static func sidebarRow(_ key: String) -> String { "memoir.navigation.sidebar.row.\(SharedAccessibilityID.slug(key))" }
  static func logHubRow(_ key: String) -> String { "memoir.navigation.log-hub.row.\(SharedAccessibilityID.slug(key))" }
  static func toolbarLink(_ key: String) -> String { "memoir.navigation.toolbar.link.row.\(SharedAccessibilityID.slug(key))" }
  static func toolbarMenu(_ key: String) -> String { "memoir.navigation.toolbar.menu.row.\(SharedAccessibilityID.slug(key))" }
  static func toolbarMenuItem(_ key: String) -> String { "memoir.navigation.toolbar.menu-item.row.\(SharedAccessibilityID.slug(key))" }

  static let fixed: [String] = [
    logHubFooter
  ]
}
