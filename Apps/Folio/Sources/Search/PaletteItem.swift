import FolioCore
import Foundation
import ShadowDesignSystem

/// What the palette can do beside opening pages, in the order it lists them.
nonisolated enum PaletteAction: String, CaseIterable, Hashable {
  case newPage, quickNote, newFromTemplate, search
  case openInNewWindow, tags, move, history, exportPage
  case importFiles, exportWorkspace
  case home, templates, conflicts, trash, settings

  /// Whether it acts on the page the window shows.
  var needsPage: Bool {
    switch self {
    case .openInNewWindow, .tags, .move, .history, .exportPage: true
    default: false
    }
  }

  var title: LocalizedStringResource {
    switch self {
    case .newPage: LocalizedStringResource("New Page", table: "Search")
    case .quickNote: LocalizedStringResource("Quick Note", table: "Search")
    case .newFromTemplate: LocalizedStringResource("New from Template…", table: "Search")
    case .search: LocalizedStringResource("Search Workspace", table: "Search")
    case .openInNewWindow: LocalizedStringResource("Open in New Window", table: "Search")
    case .tags: LocalizedStringResource("Tags…", table: "Search")
    case .move: LocalizedStringResource("Move to…", table: "Search")
    case .history: LocalizedStringResource("Version History…", table: "Search")
    case .exportPage: LocalizedStringResource("Export Page…", table: "Search")
    case .importFiles: LocalizedStringResource("Import…", table: "Search")
    case .exportWorkspace: LocalizedStringResource("Export Workspace…", table: "Search")
    case .home: LocalizedStringResource("Go to Home", table: "Search")
    case .templates: LocalizedStringResource("Go to Templates", table: "Search")
    case .conflicts: LocalizedStringResource("Go to Conflicts", table: "Search")
    case .trash: LocalizedStringResource("Go to Trash", table: "Search")
    case .settings: LocalizedStringResource("Settings", table: "Search")
    }
  }

  /// Other words it is found by, separated by commas so that a language can have as many as it needs.
  var keywords: LocalizedStringResource? {
    switch self {
    case .newPage: LocalizedStringResource("create, add, note", table: "Search")
    case .quickNote: LocalizedStringResource("jot, write down, new", table: "Search")
    case .search: LocalizedStringResource("find, look for", table: "Search")
    case .tags: LocalizedStringResource("label, category", table: "Search")
    case .history: LocalizedStringResource("restore, earlier, versions", table: "Search")
    case .exportPage: LocalizedStringResource("save, Markdown, share", table: "Search")
    case .importFiles: LocalizedStringResource("open, Markdown, add files", table: "Search")
    case .exportWorkspace: LocalizedStringResource("backup, save, archive", table: "Search")
    case .conflicts: LocalizedStringResource("sync, differences", table: "Search")
    case .trash: LocalizedStringResource("deleted, bin", table: "Search")
    case .settings: LocalizedStringResource("preferences, options, sync, storage", table: "Search")
    case .newFromTemplate, .openInNewWindow, .move, .home, .templates: nil
    }
  }

  var systemImage: String {
    switch self {
    case .newPage: "square.and.pencil"
    case .quickNote: "note.text.badge.plus"
    case .newFromTemplate, .templates: "square.on.square.dashed"
    case .search: "magnifyingglass"
    case .openInNewWindow: "macwindow.badge.plus"
    case .tags: "tag"
    case .move: "folder"
    case .history: "clock.arrow.circlepath"
    case .exportPage, .exportWorkspace: "square.and.arrow.up"
    case .importFiles: "square.and.arrow.down"
    case .home: "house"
    case .conflicts: "arrow.triangle.branch"
    case .trash: "trash"
    case .settings: "gearshape"
    }
  }

  /// As the menu bar has it, so that using the palette teaches it.
  var shortcut: String? {
    switch self {
    case .newPage: "⌘N"
    case .quickNote: "⌃⌘N"
    case .newFromTemplate: "⌥⌘N"
    case .search: "⇧⌘F"
    case .exportPage: "⇧⌘E"
    case .importFiles: "⇧⌘I"
    case .home: "⌘1"
    case .templates: "⌘3"
    case .trash: "⌘4"
    case .settings: "⌘,"
    case .openInNewWindow, .tags, .move, .history, .exportWorkspace, .conflicts: nil
    }
  }
}

nonisolated enum PaletteTarget: Hashable {
  case place(FolioPlace, focus: FolioNavigator.BlockFocus?)
  case action(PaletteAction)
  /// One with questions is asked in the template sheet first.
  case template(TemplateID, hasForm: Bool)
  case newPage(String)
  case search(String)
}

nonisolated struct PaletteItem: Identifiable, Equatable {
  enum Icon: Equatable {
    case page(PageIcon?, PageVariant)
    case symbol(String)
  }

  let id: String
  let target: PaletteTarget
  let icon: Icon
  let title: String
  /// What to mark in the title, in UTF-16 offsets.
  var marks: [Range<Int>] = []
  var subtitle: String?
  var shortcut: String?
}

nonisolated struct PaletteSection: Identifiable, Equatable {
  enum Kind: String {
    case recent, pages, text, actions, templates, more

    var title: LocalizedStringResource? {
      switch self {
      case .recent: LocalizedStringResource("Recent", table: "Search")
      case .pages: LocalizedStringResource("Pages", table: "Search")
      case .text: LocalizedStringResource("In the text", table: "Search")
      case .actions: LocalizedStringResource("Actions", table: "Search")
      case .templates: LocalizedStringResource("Templates", table: "Search")
      case .more: nil
      }
    }
  }

  let kind: Kind
  let items: [PaletteItem]

  var id: Kind { kind }
}

nonisolated extension PaletteItem {
  init(_ match: QuickOpenMatch) {
    self.init(
      id: "page/\(match.id.text)", target: .place(.page(match.id), focus: nil), icon: .page(match.page.icon, match.page.variant.known ?? .page),
      title: SearchWords.title(of: match.page), marks: match.ranges, subtitle: SearchWords.path(match.path))
  }

  init(_ action: PaletteAction, marks: [Range<Int>] = []) {
    self.init(
      id: "action/\(action.rawValue)", target: .action(action), icon: .symbol(action.systemImage), title: String(localized: action.title), marks: marks,
      shortcut: action.shortcut)
  }

  init(_ template: TemplateSummary, marks: [Range<Int>] = []) {
    let icon = Icon.page(template.icon, template.variant == .database ? .database : .page)
    self.init(
      id: "template/\(template.id.text)", target: .template(template.id, hasForm: template.hasForm), icon: icon, title: SearchWords.title(template.name), marks: marks,
      subtitle: template.summary.isEmpty ? nil : template.summary)
  }

  /// The best place in a page's text, under the page's name.
  static func text(_ hit: SearchHit) -> PaletteItem? {
    guard let match = hit.matches.first else { return nil }
    let target = SearchTarget(page: hit.id, place: match.place)
    let snippet = match.snippet
    let start = snippet.isCutAtStart ? 1 : 0
    return PaletteItem(
      id: "text/\(target.id)", target: .place(hit.destination, focus: target.focus), icon: .page(hit.page.icon, hit.page.variant.known ?? .page),
      title: (snippet.isCutAtStart ? "…" : "") + snippet.text + (snippet.isCutAtEnd ? "…" : ""),
      marks: snippet.matches.map { $0.lowerBound + start..<$0.upperBound + start }, subtitle: SearchWords.title(of: hit.page))
  }
}

/// The parts of the palette that are matched by their names and not by the core.
nonisolated enum PaletteMatcher {
  struct Match: Equatable {
    var score: Int
    var marks: [Range<Int>]
    /// The words stand in the name as they were typed.
    var isWhole: Bool
  }

  static func match(_ text: String, in title: String, keywords: [String] = []) -> Match? {
    if let match = ShadowCommandMatcher.match(text, in: title) {
      let marks = marks(match.matchedOffsets, in: title)
      return Match(score: match.score, marks: marks, isWhole: marks.count == 1)
    }
    // A name that was found by another word comes after every name that has the letters itself.
    let scores = keywords.compactMap { keyword in ShadowCommandMatcher.match(text, in: keyword).flatMap { marks($0.matchedOffsets, in: keyword).count == 1 ? $0.score : nil } }
    return scores.max().map { Match(score: $0 / 100, marks: [], isWhole: false) }
  }

  static func actions(_ text: String, among actions: [PaletteAction]) -> [(item: PaletteItem, match: Match)] {
    best(actions) { action in
      match(text, in: String(localized: action.title), keywords: action.keywords.map(words(of:)) ?? [])
    } item: {
      PaletteItem($0, marks: $1)
    }
  }

  static func templates(_ text: String, among templates: [TemplateSummary]) -> [(item: PaletteItem, match: Match)] {
    best(templates) {
      match(text, in: $0.name)
    } item: {
      PaletteItem($0, marks: $1)
    }
  }

  private static func best<Element>(
    _ elements: [Element], match: (Element) -> Match?, item: (Element, [Range<Int>]) -> PaletteItem
  ) -> [(item: PaletteItem, match: Match)] {
    let found = elements.compactMap { element in match(element).map { (item(element, $0.marks), $0) } }
    return found.enumerated().sorted { $0.element.1.score == $1.element.1.score ? $0.offset < $1.offset : $0.element.1.score > $1.element.1.score }.map {
      ($0.element.0, $0.element.1)
    }
  }

  private static func words(of list: LocalizedStringResource) -> [String] {
    String(localized: list).split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
  }

  /// Neighboring characters as ranges of UTF-16 offsets, which is what titles are marked by.
  static func marks(_ offsets: [Int], in title: String) -> [Range<Int>] {
    let matched = Set(offsets)
    var marks = [Range<Int>]()
    var position = 0
    for (offset, character) in title.enumerated() {
      let end = position + character.utf16.count
      if matched.contains(offset) {
        if let last = marks.last, last.upperBound == position { marks[marks.count - 1] = last.lowerBound..<end } else { marks.append(position..<end) }
      }
      position = end
    }
    return marks
  }
}
