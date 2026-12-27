import CoreGraphics
import FolioCore
import Foundation
import Observation

/// The workspace's tree as one window shows it: its lines, the chosen one, and where something dragged would land.
@MainActor
@Observable
final class SidebarOutline {
  private(set) var lines: [SidebarTree.Line] = []
  private(set) var drop: OutlineDrop?
  /// Where the sidebar goes once the arrow keys rest, so that running past pages does not open each of them.
  private var ahead: SidebarItem?
  /// The favorite the owner opened the page on screen from.
  private var favorite: PageID?
  /// The line to bring into view, since the page was opened from elsewhere.
  private(set) var sought: PageID?

  @ObservationIgnored private let services: FolioServices
  @ObservationIgnored private let window: FolioWindowModel
  @ObservationIgnored private var index: [PageID: Int] = [:]
  /// Pages shown open only because the page on screen is inside them; they close again when the owner goes elsewhere.
  @ObservationIgnored private var revealed: Set<PageID> = []
  @ObservationIgnored private var root: FolioPlace?
  @ObservationIgnored private var lastStep: ContinuousClock.Instant?
  @ObservationIgnored private var opening: Task<Void, Never>?
  @ObservationIgnored private var springing: Task<Void, Never>?

  init(services: FolioServices, window: FolioWindowModel) {
    self.services = services
    self.window = window
  }

  private var library: WorkspaceLibrary { services.library }
  private var navigator: FolioNavigator { window.navigator }
  var actions: PageActions { PageActions(services: services, window: window) }

  /// Works the lines out again. A page opened from outside the sidebar is revealed in it once.
  func refresh() {
    guard let tree = library.tree else { return }
    if root != navigator.root {
      root = navigator.root
      revealed = []
      if favorite != root?.page { favorite = nil }
      if let page = root?.page, favorite == nil, tree[page] != nil {
        revealed = Set(tree.ancestors(of: page))
        sought = page
      }
    }
    let new = tree.lines(open: library.openPages.union(revealed))
    guard new != lines else { return }
    lines = new
    index = Dictionary(uniqueKeysWithValues: new.indices.map { (new[$0].id, $0) })
  }

  /// The row of the page on screen, or of the nearest one before it that has a row. On the Mac it stays with the page the stack began with: there a split view takes the pages off
  /// its detail stack whenever the sidebar's selection changes.
  var selection: SidebarItem? {
    if let ahead { return ahead }
    let visit = navigator.visit
    if let favorite, visit.root.page == favorite, Self.staysWithRoot || visit.path.isEmpty { return .favorite(favorite) }
    for place in (Self.staysWithRoot ? [visit.root] : [visit.root] + visit.path).reversed() {
      guard let page = place.page else { return .place(place) }
      if !lines.isEmpty, index[page] != nil { return .place(place) }
      if library.isFavorite(page) { return .favorite(page) }
    }
    return nil
  }

  func choose(_ item: SidebarItem) {
    // A click both selects a row and taps it.
    guard selection != item || navigator.place != item.place else { return }
    let now = ContinuousClock.now
    let isRunning = lastStep.map { now - $0 < Self.runningPace } ?? false
    lastStep = now
    opening?.cancel()
    guard isRunning, item != ahead else { return open(item) }
    ahead = item
    opening = Task {
      try? await Task.sleep(for: Self.rest)
      if !Task.isCancelled { open(item) }
    }
  }

  /// Clicking the row of the page on screen's own root goes back to it; the selection itself does not change then.
  func open(_ item: SidebarItem) {
    ahead = nil
    if case .favorite(let page) = item { favorite = page } else { favorite = nil }
    guard navigator.place != item.place else { return }
    // What was revealed stays as it is under the pointer.
    library.setOpen(true, revealed)
    if let page = item.place.page, index[page] != nil { root = item.place }
    navigator.open(item.place)
    refresh()
  }

  func foundSought() { sought = nil }

  func setOpen(_ isOpen: Bool, _ page: PageID) {
    if !isOpen { revealed.remove(page) }
    library.setOpen(isOpen, [page])
    refresh()
  }

  // Keyboard

  /// Opens the selected page's branch, or goes to its first subpage when it is open.
  func expandSelection() -> Bool {
    guard let line = selectedLine, line.hasChildren else { return false }
    if line.isOpen, let index = index[line.id], lines.indices.contains(index + 1) { choose(.place(.page(lines[index + 1].id))) } else { setOpen(true, line.id) }
    return true
  }

  /// Closes the selected page's branch, or goes to the page it is in when it is closed.
  func collapseSelection() -> Bool {
    guard let line = selectedLine else { return false }
    if line.isOpen {
      setOpen(false, line.id)
    } else {
      guard let parent = library.tree?.ancestors(of: line.id).last else { return false }
      choose(.place(.page(parent)))
    }
    return true
  }

  var selectedLine: SidebarTree.Line? {
    guard case .place(.page(let page)) = selection else { return nil }
    return index[page].map { lines[$0] }
  }

  /// Moves a page one place among its siblings, which is what dragging does for whoever cannot drag.
  func step(_ page: PageID, by offset: Int) {
    guard let target = neighbor(of: page, at: offset) else { return }
    window.perform(LibraryErrors.headline) { [services, library] in
      let container = library.tree?.ancestors(of: page).last.map(PageContainer.page) ?? .workspace
      try await PageWrites(services.workspace).move([page], to: container, at: offset < 0 ? .before(target) : .after(target))
    }
  }

  func neighbor(of page: PageID, at offset: Int) -> PageID? {
    guard let tree = library.tree else { return nil }
    let siblings = tree.children(of: tree.ancestors(of: page).last).map(\.id)
    guard let index = siblings.firstIndex(of: page), siblings.indices.contains(index + offset) else { return nil }
    return siblings[index + offset]
  }

  // Dragging

  func drag(_ pages: [PageID], over page: PageID, height fraction: CGFloat, depth: Int) {
    guard let tree = library.tree, let index = index[page] else { return clearDrop() }
    show(OutlineDrop.plan(pages, onto: index, height: fraction, depth: depth, lines: lines, tree: tree))
  }

  /// Only the line the pointer is still over may clear the mark: the next line is entered before the last one is left.
  func dragLeft(_ page: PageID) { if drop?.line == page { clearDrop() } }

  /// Between two lines, or below the last one, where no line took them.
  func insert(_ pages: [PageID], at index: Int) {
    guard let line = lines.indices.contains(index) ? lines[index] : lines.last else { return }
    drag(pages, over: line.id, height: lines.indices.contains(index) ? 0 : 1, depth: 0)
    performDrop(pages)
  }

  @discardableResult
  func performDrop(_ pages: [PageID]) -> Bool {
    defer { clearDrop() }
    guard let drop else { return false }
    actions.move(pages, to: drop.container, at: drop.position)
    return true
  }

  private func show(_ new: OutlineDrop?) {
    guard drop != new else { return }
    drop = new
    springing?.cancel()
    springing = nil
    guard let new, new.mark == .inside, let line = index[new.line].map({ lines[$0] }), line.hasChildren, !line.isOpen else { return }
    springing = Task {
      try? await Task.sleep(for: Self.springDelay)
      if !Task.isCancelled { setOpen(true, new.line) }
    }
  }

  private func clearDrop() { show(nil) }

  private static var staysWithRoot: Bool {
    #if os(macOS)
      true
    #else
      false
    #endif
  }

  private static let runningPace: Duration = .milliseconds(250)
  private static let rest: Duration = .milliseconds(200)
  private static let springDelay: Duration = .milliseconds(700)
}
