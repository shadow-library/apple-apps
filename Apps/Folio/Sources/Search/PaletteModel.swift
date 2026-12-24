import FolioCore
import Foundation
import Observation
import ShadowAppShell
import ShadowDesignSystem

/// Fills the palette for what is typed: page titles at once, words in texts a moment later. It lives for as long as the palette is open.
@MainActor
@Observable
final class PaletteModel {
  private nonisolated static let typingPause = Duration.milliseconds(150)
  private nonisolated static let pointerPause = Duration.milliseconds(300)
  private nonisolated static let pageLimit = 8
  private nonisolated static let textLimit = 6

  private nonisolated struct Contents: Sendable, Equatable {
    var pages: QuickOpen
    var templates: [TemplateSummary]
    var conflicts: Int
  }

  var text = ""
  private(set) var sections: [PaletteSection] = []
  private(set) var cursor = ShadowCommandCursor()
  private(set) var isLoading = true
  /// Why no pages are offered.
  private(set) var failure: PresentedError?
  /// The words the sections were made for; nil until the first are there.
  private(set) var answered: String?
  /// Return was pressed before there was an answer to the last words. It is kept until there is one: whether for a window of its own.
  private(set) var owedRun: Bool?
  @ObservationIgnored private let page: PageID?
  @ObservationIgnored private let opensWindows: Bool
  @ObservationIgnored private var keysMoved: ContinuousClock.Instant?
  @ObservationIgnored private var contents: Contents?
  @ObservationIgnored private var titles: [PaletteItem] = []
  @ObservationIgnored private var titleIsWhole = false
  @ObservationIgnored private var texts: [PaletteItem] = []

  /// `page` is the one the window shows.
  init(page: PageID?, opensWindows: Bool = true) {
    self.page = page
    self.opensWindows = opensWindows
  }

  var query: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

  var selected: PaletteItem? { cursor.selection.flatMap(item(_:)) }

  func item(_ id: String) -> PaletteItem? { sections.lazy.flatMap(\.items).first { $0.id == id } }

  func moveDown() {
    keysMoved = .now
    cursor.moveDown()
  }

  func moveUp() {
    keysMoved = .now
    cursor.moveUp()
  }

  /// The pointer came over a row. It also does when the arrow keys scroll the rows under it, which must not take the selection away from them.
  func point(at id: String) {
    if let keysMoved, .now - keysMoved < Self.pointerPause { return }
    cursor.select(id)
  }

  /// The item Return runs now; nil while the answer to the last words is still on its way, and it is run then.
  func itemToRun(inNewWindow: Bool) -> PaletteItem? {
    guard answered == query else {
      owedRun = inNewWindow
      return nil
    }
    return selected
  }

  func forgetOwedRun() { owedRun = nil }

  func load(from workspace: FolioWorkspace) async {
    do {
      contents = try await workspace.read { reads in
        Contents(
          pages: try QuickOpen.load(in: reads), templates: try TemplateList.load(in: reads).pages,
          conflicts: try ConflictList.count(in: reads) + RecoveredPages.load(in: reads).count)
      }
    } catch {
      failure = FolioErrors.presented(error)
    }
    guard !Task.isCancelled else { return }
    isLoading = false
    await match(in: workspace, pausing: false)
  }

  /// Answers the words as they are now; the task it runs in is cancelled by the next letter.
  func match(in workspace: FolioWorkspace, pausing: Bool = true) async {
    guard !isLoading else { return }
    let query = query
    let isNew = query != answered
    if let contents {
      // One more than is shown, since the page on screen is left out.
      let found = await Self.titles(query, in: contents.pages, limit: Self.pageLimit + 1)
      guard !Task.isCancelled, query == self.query else { return }
      titles = found.filter { $0.id != page }.prefix(Self.pageLimit).map(PaletteItem.init)
      titleIsWhole = titles.first.map { $0.marks.count == 1 } ?? false
    }
    if let answered, !query.hasPrefix(answered) || answered.isEmpty { texts = [] }
    rebuild(for: query, keepingSelection: !isNew)
    guard query.count >= 2 else {
      if !texts.isEmpty {
        texts = []
        rebuild(for: query, keepingSelection: true)
      }
      return
    }
    if pausing { try? await Task.sleep(for: Self.typingPause) }
    guard !Task.isCancelled else { return }
    let found = try? await WorkspaceSearch(workspace).search(SearchQuery(query), limit: Self.textLimit * 2, matchesPerPage: 1)
    guard !Task.isCancelled, query == self.query else { return }
    texts = Array((found?.hits ?? []).compactMap(PaletteItem.text).prefix(Self.textLimit))
    rebuild(for: query, keepingSelection: true)
  }

  private func rebuild(for query: String, keepingSelection: Bool) {
    sections = Self.sections(
      for: query, titles: titles, titleIsWhole: titleIsWhole, texts: texts, actions: actions, templates: contents?.templates ?? [])
    let ids = sections.flatMap { $0.items.map(\.id) }
    if keepingSelection { cursor.reconcile(with: ids) } else { cursor = ShadowCommandCursor(ids: ids) }
    answered = query
  }

  private var actions: [PaletteAction] {
    PaletteAction.allCases.filter { action in
      switch action {
      case .conflicts: (contents?.conflicts ?? 0) > 0
      case .openInNewWindow: opensWindows && page != nil
      default: !action.needsPage || page != nil
      }
    }
  }

  /// Pages come first, unless an action has the words in its name as they were typed and no page does.
  nonisolated static func sections(
    for query: String, titles: [PaletteItem], titleIsWhole: Bool, texts: [PaletteItem], actions: [PaletteAction], templates: [TemplateSummary]
  ) -> [PaletteSection] {
    guard !query.isEmpty else {
      return [PaletteSection(kind: .recent, items: titles), PaletteSection(kind: .actions, items: actions.map { PaletteItem($0) })].filter { !$0.items.isEmpty }
    }
    let found = PaletteMatcher.actions(query, among: actions)
    let pages = PaletteSection(kind: .pages, items: titles)
    let acts = PaletteSection(kind: .actions, items: found.map(\.item))
    let actionsFirst = !titleIsWhole && found.first?.match.isWhole == true
    let more = [
      PaletteItem(
        id: "more/new-page", target: .newPage(query), icon: .symbol("plus"), title: String(localized: "New Page “\(query)”", table: "Search")),
      PaletteItem(id: "more/search", target: .search(query), icon: .symbol("magnifyingglass"), title: String(localized: "Search for “\(query)”", table: "Search")),
    ]
    let made = PaletteSection(kind: .templates, items: PaletteMatcher.templates(query, among: templates).prefix(5).map(\.item))
    let sections = (actionsFirst ? [acts, pages] : [pages, acts]) + [made]
    let text = PaletteSection(kind: .text, items: texts)
    let first = sections.prefix(1)
    return (first + [text] + sections.dropFirst() + [PaletteSection(kind: .more, items: more)]).filter { !$0.items.isEmpty }
  }

  @concurrent
  private nonisolated static func titles(_ text: String, in pages: QuickOpen, limit: Int) async -> [QuickOpenMatch] { pages.matches(for: text, limit: limit) }
}
