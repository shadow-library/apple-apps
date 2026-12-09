import MemoirCore
import Observation

/// The place in the app, kept across layouts and module changes: the sidebar's screen with the details pushed above it, and each tab's stack. A layout
/// change carries the place over, so an iPad resize shows the same screen. Stacks drop every place the modules hide, so a stale link elsewhere pushes
/// nothing, and a module change falls back from a hidden screen or tab.
@MainActor
@Observable
final class MemoirNavigator {
  private(set) var map: MemoirNavigationMap
  let journalDraft = JournalDraft()
  var selection: MemoirDestination {
    didSet { if selection != oldValue { detailPath = [] } }
  }
  var detailPath: [MemoirRoute] = [] {
    didSet { if map.kept(detailPath) != detailPath { detailPath = map.kept(detailPath) } }
  }
  var tab: MemoirTab
  var wantsMealEntry = false
  private(set) var pendingRoutes: PendingRoutes?
  var paths: [MemoirTab: [MemoirRoute]] = [:] {
    didSet { if kept(paths) != paths { paths = kept(paths) } }
  }
  /// Nil until the shell first reads its size class, which places nothing: the first layout opens at the first screen or tab.
  var layout: MemoirLayout? {
    didSet {
      guard let layout, let oldValue, layout != oldValue else { return }
      pendingRoutes = nil
      switch layout {
      case .tabs: enterTabs()
      case .sidebar: enterSidebar()
      }
    }
  }

  init(layout: MemoirLayout? = nil, modules: ModuleSelection = .all) {
    let map = MemoirNavigationMap(modules)
    self.map = map
    selection = map.firstDestination
    tab = map.firstTab
    self.layout = layout
  }

  var modules: ModuleSelection {
    get { map.modules }
    set {
      guard newValue != map.modules else { return }
      journalDraft.cancelLeave()
      map = MemoirNavigationMap(newValue)
      fallBackInSidebar()
      fallBackInTabs()
    }
  }

  func select(_ destination: MemoirDestination) {
    guard destination != selection else { return }
    guard selection == .journal, journalDraft.hasUnsavedText else {
      selection = destination
      return
    }
    journalDraft.requestLeave { [weak self] in self?.selection = destination }
  }

  /// A tab chosen again goes back to its root; unsaved journal text in its stack asks first.
  func choose(tab chosen: MemoirTab) {
    guard chosen == tab else {
      tab = chosen
      return
    }
    guard let stack = paths[chosen], !stack.isEmpty else { return }
    guard stack.contains(.destination(.journal)), journalDraft.hasUnsavedText else {
      paths[chosen] = []
      return
    }
    journalDraft.requestLeave { [weak self] in self?.paths[chosen] = [] }
  }

  func open(_ destination: MemoirDestination, pushing routes: [MemoirRoute] = [], addingMeal: Bool = false) {
    guard map.shows(destination) else { return }
    guard layout != .tabs, selection == .journal, destination != .journal, journalDraft.hasUnsavedText else {
      place(destination, pushing: routes, addingMeal: addingMeal)
      return
    }
    journalDraft.requestLeave { [weak self] in self?.place(destination, pushing: routes, addingMeal: addingMeal) }
  }

  func addMeal() {
    open(.meals, addingMeal: true)
  }

  func add(_ add: MemoirAdd) {
    guard add != .meal else { return addMeal() }
    open(add.destination, pushing: add.routes)
  }

  func log(_ choice: MemoirLogChoice) {
    guard let add = choice.add else { return open(choice.destination) }
    self.add(add)
  }

  func consumePendingRoutes(for destination: MemoirDestination) {
    guard let pending = pendingRoutes, pending.destination == destination, selection == destination else { return }
    pendingRoutes = nil
    detailPath = pending.routes
  }

  func push(_ destination: MemoirDestination, in tab: MemoirTab) {
    paths[tab, default: []].append(.destination(destination))
  }

  func push(_ route: MemoirRoute) {
    guard map.shows(route) else { return }
    guard layout == .tabs else { return detailPath.append(route) }
    paths[tab, default: []].append(route)
  }

  private func place(_ destination: MemoirDestination, pushing routes: [MemoirRoute], addingMeal: Bool) {
    wantsMealEntry = addingMeal
    guard layout == .tabs else {
      selection = destination
      detailPath = []
      pendingRoutes = routes.isEmpty ? nil : PendingRoutes(destination: destination, routes: routes)
      return
    }
    pendingRoutes = nil
    tab = map.tab(of: destination)
    paths[tab] = map.stack([.destination(destination)] + routes, in: tab)
  }

  private func kept(_ paths: [MemoirTab: [MemoirRoute]]) -> [MemoirTab: [MemoirRoute]] {
    paths.filter { map.shows(tab: $0.key) }.mapValues(map.kept)
  }

  private func fallBackInSidebar() {
    if !map.shows(selection) { selection = map.firstDestination }
    detailPath = map.kept(detailPath)
  }

  /// The tab shown keeps its stack; a hidden tab's stack moves onto the stack of the tab holding its first screen, or the first tab opens at its root.
  private func fallBackInTabs() {
    let current = tab
    let stack = paths[current] ?? []
    if map.shows(tab: current) {
      paths[current] = map.stack(stack, in: current)
    } else if case .destination(let destination)? = map.kept(stack).first {
      tab = map.tab(of: destination)
      paths[tab] = map.stack((paths[tab] ?? []) + stack, in: tab)
    } else {
      tab = map.firstTab
    }
    for other in paths.keys where other != tab {
      paths[other] = map.stack(paths[other] ?? [], in: other)
    }
  }

  private func enterTabs() {
    tab = map.tab(of: selection)
    paths[tab] = (selection == map.root(of: tab) ? [] : [.destination(selection)]) + detailPath
  }

  private func enterSidebar() {
    let stack = paths[tab] ?? []
    guard let index = stack.lastIndex(where: { $0.destination != nil }), let destination = stack[index].destination else {
      selection = map.root(of: tab) ?? map.listed(in: tab).first ?? map.firstDestination
      detailPath = stack
      return
    }
    selection = destination
    detailPath = Array(stack[stack.index(after: index)...])
  }
}

struct PendingRoutes: Equatable {
  let destination: MemoirDestination
  let routes: [MemoirRoute]
}
