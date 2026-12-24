import FolioCore
import Foundation
import Observation

/// The menu at the caret: blocks after a slash, pages and dates after an `@`, pages after `[[`. The text view keeps the keyboard, so the menu is told which keys
/// were pressed.
@MainActor
@Observable
final class CaretMenu {
  let kind: TypingTrigger.Kind
  private(set) var sections: [CaretMenuSection] = []
  private(set) var highlight = CaretMenuHighlight()
  /// Rises with each arrow key, so that the list scrolls after the keys and not under the pointer.
  private(set) var moves = 0
  /// What was typed to open it and since; empty at the caret for a menu opened by a button.
  private(set) var range: Range<Int>
  private(set) var query = ""

  @ObservationIgnored private let workspace: FolioWorkspace?
  @ObservationIgnored private let today: CivilDate
  @ObservationIgnored private var titles: QuickOpen?
  @ObservationIgnored private var pages: (query: String, found: [QuickOpenMatch]) = ("", [])
  @ObservationIgnored private var isTemplate = false
  @ObservationIgnored private var loading: Task<Void, Never>?
  @ObservationIgnored private var matching: Task<Void, Never>?
  /// Called when an answer that came later changes what is offered.
  @ObservationIgnored var changed: () -> Void = {}

  init(_ kind: TypingTrigger.Kind, range: Range<Int>, query: String, page: PageID?, workspace: FolioWorkspace?, today: CivilDate) {
    self.kind = kind
    self.range = range
    self.query = query
    self.workspace = workspace
    self.today = today
    offer(keeping: false)
    if kind == .command { lookUp(page) } else { loadTitles() }
  }

  var isEmpty: Bool { sections.isEmpty }
  /// Only pages are still being looked up, so there may be more in a moment.
  var isWaiting: Bool { kind != .command && titles == nil && workspace != nil }

  func search(_ query: String, range: Range<Int>) {
    self.range = range
    guard query != self.query else { return }
    self.query = query
    offer(keeping: false)
    match()
  }

  /// The keys that go to the menu instead of the text. Return is the text's own when no line is chosen.
  func answers(_ key: TextKey) -> Bool {
    guard !isEmpty else { return false }
    return switch key {
    case .up, .down, .escape: true
    case .enter, .tab: highlight.id != nil
    case .softReturn, .backtab, .left, .right, .backspace, .deleteForward, .selectAll: false
    }
  }

  var highlighted: CaretMenuItem? { item(highlight.id) }

  func move(by step: Int) {
    highlight.move(by: step)
    moves += 1
  }

  func point(at id: String) { highlight.point(at: id) }

  /// The line Return takes, for what is typed now even when the pages of an earlier word are still on screen.
  func chosen() -> CaretMenuItem? {
    if let titles, pages.query != query {
      matching?.cancel()
      pages = (query, titles.matches(for: query, limit: CaretMenuItems.pageLimit))
      offer(keeping: true)
    }
    return item(highlight.id)
  }

  func close() {
    loading?.cancel()
    matching?.cancel()
    changed = {}
  }

  private func item(_ id: String?) -> CaretMenuItem? { sections.lazy.flatMap(\.items).first { $0.id == id } }

  private func offer(keeping: Bool) {
    sections =
      switch kind {
      case .command: CaretMenuItems.commands(query, isTemplate: isTemplate)
      case .mention, .pageLink: CaretMenuItems.mentions(query, pages: pages.found, today: today, offersDates: kind == .mention)
      }
    highlight.offer(sections, choosesNewPage: kind == .pageLink && !isWaiting, keeping: keeping)
  }

  private func loadTitles() {
    guard let workspace else { return }
    loading = Task { [weak self] in
      let titles = try? await workspace.read { reads in try QuickOpen.load(in: reads) }
      guard let self, !Task.isCancelled, let titles else { return }
      self.titles = titles
      match()
    }
  }

  private func match() {
    guard let titles else { return }
    matching?.cancel()
    let wanted = query
    matching = Task { [weak self] in
      let found = await Self.matches(titles, wanted)
      guard let self, !Task.isCancelled, query == wanted else { return }
      pages = (wanted, found)
      offer(keeping: true)
      changed()
    }
  }

  @concurrent
  private nonisolated static func matches(_ titles: QuickOpen, _ query: String) async -> [QuickOpenMatch] { titles.matches(for: query, limit: CaretMenuItems.pageLimit) }

  /// A condition only means something in the content of a template.
  private func lookUp(_ page: PageID?) {
    guard let page, let workspace else { return }
    loading = Task { [weak self] in
      let references = try? await workspace.read { reads in try PageReferences.load([page], in: reads) }
      guard let self, !Task.isCancelled, case .template = references?[page]?.standing else { return }
      isTemplate = true
      offer(keeping: true)
      changed()
    }
  }
}
