import FolioCore
import SwiftUI

/// A page's title as the library shows it. A page without one still needs something to be called by.
nonisolated enum PageWords {
  static func title(_ title: String) -> String { title.isEmpty ? untitled : title }
  static func title(_ page: PageSummary) -> String { title(page.title) }

  static func text(_ page: PageSummary) -> Text { Text(verbatim: title(page)) }

  /// Where a page is, outermost first; the workspace itself when it is at the top.
  static func path(_ path: [PageSummary]) -> String { path.isEmpty ? workspace : path.map(title).joined(separator: " / ") }

  static func kind(_ variant: PageVariant?) -> LocalizedStringResource {
    switch variant {
    case .folder: LocalizedStringResource("Folder", table: "Workspace")
    case .database: LocalizedStringResource("Database", table: "Workspace")
    case .page, nil: LocalizedStringResource("Page", table: "Workspace")
    }
  }

  static var untitled: String { String(localized: "Untitled", table: "Workspace") }
  static var workspace: String { String(localized: "Workspace", table: "Workspace") }

  /// What the owner calls the workspace.
  static func workspace(_ settings: SettingsRecord?) -> String { if let name = settings?.name, !name.isEmpty { name } else { workspace } }
}
