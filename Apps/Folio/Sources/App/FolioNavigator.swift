import FolioCore
import Observation
import ShadowAppShell

nonisolated enum FolioLayout {
  case tabs, columns
}

/// Where a window is, kept across layouts: the sidebar's choice with the pages opened from it above it, and each tab's stack. A layout change carries the
/// place over, so an iPad resize shows the same page.
@MainActor
@Observable
final class FolioNavigator {
  private(set) var root = FolioPlace.home
  let roots: DetailRoots<FolioPlace>
  var path: [FolioPlace] = []
  var tab = FolioTab.workspace
  var paths: [FolioTab: [FolioPlace]] = [:]
  /// Set while the sheet has something to lose, so that no menu, file or notification puts another in its place.
  var isSheetBusy = false
  private var presented: FolioSheet?
  var isPaletteShown = false
  /// Raised each time the search is asked for, also while it shows, so that its field takes the caret again.
  private(set) var searchRequests = 0
  /// The block a page scrolls to and marks once it shows, as after a search or a link to a block.
  private(set) var focus: BlockFocus?
  private var pending: PendingPath?
  private var past: [Visit] = []
  private var future: [Visit] = []

  /// Nil until the window first reads its size class, which places nothing.
  var layout: FolioLayout? {
    didSet {
      guard let layout, let oldValue, layout != oldValue else { return }
      switch layout {
      case .tabs: enterTabs()
      case .columns: enterColumns()
      }
      pending = nil
    }
  }

  init(layout: FolioLayout? = nil, roots: DetailRoots<FolioPlace> = DetailRoots()) {
    self.roots = roots
    self.layout = layout
  }

  var sheet: FolioSheet? {
    get { presented }
    set {
      if newValue == nil { isSheetBusy = false }
      if !isSheetBusy { presented = newValue }
    }
  }

  /// What the window shows now.
  var place: FolioPlace {
    guard layout == .tabs else { return path.last ?? root }
    return paths[tab]?.last ?? tab.root
  }

  var page: PageID? { place.page }

  /// Goes to a place from the sidebar, a menu or a notification: nothing is left above it.
  func open(_ place: FolioPlace, focus block: BlockID? = nil) {
    remember()
    setFocus(place, block)
    if place == .search { searchRequests += 1 }
    guard layout == .tabs else { return change(root: place, path: []) }
    tab = FolioTab(of: place)
    paths[tab] = place == tab.root ? [] : [place]
  }

  /// Follows a link from the place on screen, which Back returns to.
  func push(_ place: FolioPlace, focus block: BlockID? = nil) {
    setFocus(place, block)
    guard place != self.place else { return }
    remember()
    guard layout == .tabs else { return change(root: root, path: pages + [place]) }
    paths[tab, default: []].append(place)
  }

  /// A tab chosen again goes back to its root.
  func choose(tab chosen: FolioTab) {
    guard chosen == tab else {
      tab = chosen
      return
    }
    if chosen == .search, paths[chosen]?.isEmpty ?? true { searchRequests += 1 }
    paths[chosen] = []
  }

  /// Leaves a page that has gone, in every stack that holds it.
  func forget(_ page: PageID) {
    let left = ([root] + pages).filter { $0.page != page }
    change(root: left.first ?? .home, path: Array(left.dropFirst()))
    for tab in paths.keys { paths[tab]?.removeAll { $0.page == page } }
    past.removeAll { $0.names(page) }
    future.removeAll { $0.names(page) }
  }

  /// Goes on with a page made anew of one that has gone, wherever that was open.
  func replace(_ page: PageID, with new: PageID) {
    let renamed = { (place: FolioPlace) in place.page == page ? .page(new) : place }
    change(root: renamed(root), path: pages.map(renamed))
    paths = paths.mapValues { $0.map(renamed) }
    past = past.map { Visit(root: renamed($0.root), path: $0.path.map(renamed)) }
    future = future.map { Visit(root: renamed($0.root), path: $0.path.map(renamed)) }
  }

  /// Marks a block of a page that shows inside another place, such as the content of a template, without going anywhere.
  func point(to block: BlockID, on page: PageID) { focus = BlockFocus(page: page, block: block) }

  func takeFocus(on page: PageID) -> BlockID? {
    guard let focus, focus.page == page else { return nil }
    self.focus = nil
    return focus.block
  }

  var canGoBack: Bool { !past.isEmpty }
  var canGoForward: Bool { !future.isEmpty }

  func goBack() {
    guard let visit = past.popLast() else { return }
    future.append(current)
    show(visit)
  }

  func goForward() {
    guard let visit = future.popLast() else { return }
    past.append(current)
    show(visit)
  }

  /// A split view's detail stack drops what is pushed before its new root is on screen, so the root asks for its pages once it shows.
  func consumePending(for place: FolioPlace) {
    guard let pending, pending.root == place, root == place else { return }
    self.pending = nil
    path = pending.path
  }

  func restore(root: FolioPlace, path: [FolioPlace]) {
    show(Visit(root: root, path: path))
  }

  var visit: Visit { current }

  private var current: Visit {
    guard layout == .tabs else { return Visit(root: root, path: pages) }
    let stack = paths[tab] ?? []
    return Visit(root: tab.root, path: stack)
  }

  private func remember() {
    let visit = current
    if past.last != visit { past.append(visit) }
    if past.count > Self.remembered { past.removeFirst(past.count - Self.remembered) }
    future = []
  }

  private func show(_ visit: Visit) {
    guard layout == .tabs else { return change(root: visit.root, path: visit.path) }
    tab = FolioTab(of: visit.root)
    paths[tab] = (visit.root == tab.root ? [] : [visit.root]) + visit.path
  }

  /// What is on the root, or will be once that shows.
  private var pages: [FolioPlace] { pending?.path ?? path }

  private func change(root new: FolioPlace, path pages: [FolioPlace]) {
    guard new != root || pending != nil else {
      path = pages
      return
    }
    let hadPages = !path.isEmpty
    root = new
    path = []
    pending = pages.isEmpty ? nil : PendingPath(root: new, path: pages)
    guard hadPages else { return }
    roots.watch(new) { [weak self] in
      guard let self else { return false }
      return layout != .tabs && root == new && path.isEmpty
    }
  }

  private func setFocus(_ place: FolioPlace, _ block: BlockID?) {
    focus =
      if let page = place.page, let block { BlockFocus(page: page, block: block) } else { nil }
  }

  private func enterTabs() {
    tab = FolioTab(of: root)
    paths[tab] = (root == tab.root ? [] : [root]) + pages
  }

  private func enterColumns() {
    let stack = paths[tab] ?? []
    root = tab.root
    path = stack
    guard tab == .workspace, let first = stack.first else { return }
    root = first
    path = Array(stack.dropFirst())
  }

  private static let remembered = 100

  struct Visit: Equatable {
    let root: FolioPlace
    let path: [FolioPlace]

    func names(_ page: PageID) -> Bool { root.page == page || path.contains { $0.page == page } }
  }

  nonisolated struct BlockFocus: Hashable, Sendable {
    let page: PageID
    let block: BlockID
  }

  private struct PendingPath {
    let root: FolioPlace
    let path: [FolioPlace]
  }
}
