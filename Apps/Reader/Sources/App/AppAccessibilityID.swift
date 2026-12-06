import Foundation

nonisolated enum AppAccessibilityID {
  static let root = "reader.app.root.tabs"

  static func tab(_ key: String) -> String { "reader.app.tab.row.\(key)" }

  static let fixed: [String] = [
    root
  ]
}
