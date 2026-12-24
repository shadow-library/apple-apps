import FolioCore
import Foundation

/// What the choices of a search are called.
nonisolated extension SearchType {
  var plural: LocalizedStringResource {
    switch self {
    case .page: LocalizedStringResource("Pages", table: "Search")
    case .folder: LocalizedStringResource("Folders", table: "Search")
    case .database: LocalizedStringResource("Databases", table: "Search")
    case .row: LocalizedStringResource("Rows", table: "Search")
    }
  }

  var systemImage: String {
    switch self {
    case .page: "doc.text"
    case .folder: "folder"
    case .database: "tablecells"
    case .row: "list.bullet.rectangle"
    }
  }
}

nonisolated extension SearchChoices.Age {
  var title: LocalizedStringResource {
    switch self {
    case .any: LocalizedStringResource("Any Time", table: "Search")
    case .today: LocalizedStringResource("Today", table: "Search")
    case .week: LocalizedStringResource("Past 7 Days", table: "Search")
    case .month: LocalizedStringResource("Past 30 Days", table: "Search")
    case .year: LocalizedStringResource("Past Year", table: "Search")
    }
  }
}

nonisolated enum SearchWords {
  static func title(of page: PageSummary) -> String { title(page.title) }
  static func title(_ title: String) -> String { title.isEmpty ? String(localized: "Untitled", table: "Search") : title }

  /// What was typed, for a sentence that repeats it: on one line, and no more of a long text than is needed to know it again.
  static func short(_ text: String) -> String {
    let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    return line.count > shownLength ? line.prefix(shownLength).trimmingCharacters(in: .whitespaces) + "\u{2026}" : line
  }

  private static let shownLength = 80

  /// Where a page is, outermost first; nil at the top of the workspace.
  static func path(_ pages: [PageSummary]) -> String? { pages.isEmpty ? nil : pages.map(title(of:)).joined(separator: " \u{203A} ") }
}

/// One thing the search field understands, with what putting it there adds to the text.
nonisolated enum SearchTip: String, CaseIterable, Identifiable {
  case phrase, without, tag, type, title, favorite, trash

  var id: Self { self }

  /// The syntax itself is the same in every language.
  var example: String {
    switch self {
    case .phrase: "\"weekly review\""
    case .without: "-draft"
    case .tag: "tag:work"
    case .type: "type:database"
    case .title: "in:title"
    case .favorite: "is:favorite"
    case .trash: "in:trash"
    }
  }

  var insertion: String {
    switch self {
    case .phrase: "\""
    case .without: "-"
    case .tag: "tag:"
    case .type: "type:"
    case .title, .favorite, .trash: example + " "
    }
  }

  var explanation: LocalizedStringResource {
    switch self {
    case .phrase: LocalizedStringResource("Words that stand next to each other", table: "Search")
    case .without: LocalizedStringResource("Leaves out pages with this word", table: "Search")
    case .tag: LocalizedStringResource("Only pages with this tag", table: "Search")
    case .type: LocalizedStringResource("Only this kind: page, folder, database or row", table: "Search")
    case .title: LocalizedStringResource("Only words in titles", table: "Search")
    case .favorite: LocalizedStringResource("Only your favorites", table: "Search")
    case .trash: LocalizedStringResource("Only what is in the trash", table: "Search")
    }
  }

  func added(to text: String) -> String { text.isEmpty || text.hasSuffix(" ") ? text + insertion : text + " " + insertion }
}
