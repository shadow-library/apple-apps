import Observation

/// The place in the app, kept across layouts: the sidebar's screen with the details pushed above it, and each tab's stack. A layout change carries the
/// place over, so an iPad resize shows the same screen.
@MainActor
@Observable
final class AccrueNavigator {
  var selection = AccrueDestination.overview {
    didSet { if selection != oldValue { detailPath = [] } }
  }
  var detailPath: [AccrueRoute] = []
  var tab = AccrueTab.overview
  var paths: [AccrueTab: [AccrueRoute]] = [:]
  private(set) var pendingRoutes: PendingRoutes?
  /// Nil until the shell first reads its size class, which places nothing: the first layout opens at the overview.
  var layout: AccrueLayout? {
    didSet {
      guard let layout, let oldValue, layout != oldValue else { return }
      pendingRoutes = nil
      switch layout {
      case .tabs: enterTabs()
      case .sidebar: enterSidebar()
      }
    }
  }

  init(layout: AccrueLayout? = nil) {
    self.layout = layout
  }

  var isAtTabRoot: Bool { (paths[tab] ?? []).isEmpty }

  /// A tab chosen again goes back to its root.
  func choose(tab chosen: AccrueTab) {
    guard chosen == tab else {
      tab = chosen
      return
    }
    paths[chosen] = []
  }

  func open(_ destination: AccrueDestination, pushing routes: [AccrueRoute] = []) {
    guard layout == .tabs else {
      selection = destination
      detailPath = []
      pendingRoutes = routes.isEmpty ? nil : PendingRoutes(destination: destination, routes: routes)
      return
    }
    pendingRoutes = nil
    tab = destination.tab
    paths[tab] = (destination == tab.root ? [] : [.destination(destination)]) + routes
  }

  func add(_ add: AccrueAdd) {
    open(add.destination, pushing: [.money(add.route)])
  }

  func push(_ route: AccrueRoute) {
    guard layout == .tabs else { return detailPath.append(route) }
    paths[tab, default: []].append(route)
  }

  /// A split view's detail stack drops what is pushed before its new root is on screen, so the root asks for its details once it shows.
  func consumePendingRoutes(for destination: AccrueDestination) {
    guard let pending = pendingRoutes, pending.destination == destination, selection == destination else { return }
    pendingRoutes = nil
    detailPath = pending.routes
  }

  private func enterTabs() {
    tab = selection.tab
    paths[tab] = (selection == tab.root ? [] : [.destination(selection)]) + detailPath
  }

  private func enterSidebar() {
    let stack = paths[tab] ?? []
    guard let index = stack.lastIndex(where: { $0.destination != nil }), let destination = stack[index].destination else {
      selection = tab.root
      detailPath = stack
      return
    }
    selection = destination
    detailPath = Array(stack[stack.index(after: index)...])
  }
}

struct PendingRoutes: Equatable {
  let destination: AccrueDestination
  let routes: [AccrueRoute]
}
