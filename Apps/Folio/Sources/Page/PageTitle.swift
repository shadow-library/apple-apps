import FolioCore
import Foundation

/// A page without a title still needs something to be called by.
nonisolated enum PageTitle {
  static var untitled: String { String(localized: "Untitled", table: "Page") }

  static func shown(_ title: String) -> String { title.isEmpty ? untitled : title }
  static func shown(_ page: PageSummary) -> String { shown(page.title) }
}
