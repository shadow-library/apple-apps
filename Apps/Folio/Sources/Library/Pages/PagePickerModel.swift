import FolioCore
import Foundation
import Observation

/// What a place is chosen for, which says where it can be.
nonisolated enum PagePlaces: Hashable {
  /// Anywhere a page can go, inside pages and folders.
  case pages
  /// For folders, which go only into other folders.
  case folders
  /// Databases as well, where a page becomes a row.
  case pagesAndDatabases

  func offers(_ page: PageSummary) -> Bool {
    switch page.variant.known {
    case .folder: true
    case .page: self != .folders
    case .database: self == .pagesAndDatabases
    case nil: false
    }
  }
}

/// A line of the picker: the workspace itself, or a page in it.
nonisolated struct PagePlace: Identifiable, Equatable {
  let container: PageContainer
  let page: PageSummary?
  var depth = 0
  var hasChildren = false
  var isOpen = false
  /// Where a found page is, since a result stands without its branch.
  var path: String?
  /// The letters that were typed, as UTF-16 offsets into the title.
  var matches: [Range<Int>] = []

  var id: PageContainer { container }

  static let workspace = PagePlace(container: .workspace, page: nil)

  init(container: PageContainer, page: PageSummary?) {
    self.container = container
    self.page = page
  }

  init(_ page: PageSummary) {
    self.init(container: page.variant.known == .database ? .database(page.id) : .page(page.id), page: page)
  }

  /// The tree without what cannot be chosen, and without everything inside it.
  static func lines(of tree: SidebarTree, open: Set<PageID>, places: PagePlaces, excluding: Set<PageID>) -> [PagePlace] {
    var hidden: Int?
    return [workspace]
      + tree.lines(open: open.subtracting(excluding)).compactMap { line in
        if let depth = hidden {
          if line.depth > depth { return nil }
          hidden = nil
        }
        guard places.offers(line.page), !excluding.contains(line.id) else {
          hidden = line.depth
          return nil
        }
        var place = PagePlace(line.page)
        place.depth = line.depth
        place.hasChildren = tree.children(of: line.id).contains { places.offers($0) && !excluding.contains($0.id) }
        place.isOpen = line.isOpen && place.hasChildren
        return place
      }
  }

  static func found(_ matches: [QuickOpenMatch], places: PagePlaces, excluding: Set<PageID>) -> [PagePlace] {
    matches.compactMap { match in
      guard places.offers(match.page), !excluding.contains(match.page.id), !match.path.contains(where: { excluding.contains($0.id) }) else { return nil }
      var place = PagePlace(match.page)
      place.path = PageWords.path(match.path)
      place.matches = match.ranges
      return place
    }
  }
}

@MainActor
@Observable
final class PagePickerModel {
  var query = ""
  private(set) var found: [PagePlace]?
  private(set) var open: Set<PageID> = []
  @ObservationIgnored private var titles: QuickOpen?
  @ObservationIgnored private let services: FolioServices

  init(services: FolioServices) {
    self.services = services
  }

  /// Opens the tree down to where the choice is.
  func reveal(_ container: PageContainer) {
    guard let page = container.parent, let tree = services.library.tree else { return }
    open.formUnion(tree.ancestors(of: page))
  }

  func setOpen(_ isOpen: Bool, _ page: PageID) { if isOpen { open.insert(page) } else { open.remove(page) } }

  func lines(_ places: PagePlaces, excluding: Set<PageID>) -> [PagePlace] {
    if let found { return found }
    guard let tree = services.library.tree else { return [.workspace] }
    return PagePlace.lines(of: tree, open: open, places: places, excluding: excluding)
  }

  /// Runs in the task of the query, which ends when more is typed.
  func search(_ places: PagePlaces, excluding: Set<PageID>) async throws {
    let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else {
      found = nil
      return
    }
    try await Task.sleep(for: Self.typingRest)
    let titles: QuickOpen
    if let loaded = self.titles { titles = loaded } else { titles = try await services.workspace.read { try QuickOpen.load(in: $0) } }
    self.titles = titles
    let matches = await Self.matches(for: text, in: titles)
    try Task.checkCancellation()
    found = Array(PagePlace.found(matches, places: places, excluding: excluding).prefix(Self.shown))
  }

  @concurrent private static func matches(for text: String, in titles: QuickOpen) async -> [QuickOpenMatch] { titles.matches(for: text, limit: considered) }

  private static let typingRest: Duration = .milliseconds(80)
  /// Rows of databases may take many of the best places, and most pickers leave them out.
  nonisolated private static let considered = 120
  private static let shown = 40
}
