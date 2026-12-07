import Foundation
import MemoirCore

/// The modules a place needs: any one of them on shows it.
enum MemoirModuleRequirement: Hashable, Sendable {
  case always
  case anyOf(Set<MemoirModule>)

  static func module(_ module: MemoirModule) -> Self { .anyOf([module]) }

  /// Reflection reads every module's data, so it shows while any module is on.
  static let anyModule = Self.anyOf(Set(MemoirModule.allCases))

  func isMet(by selection: ModuleSelection) -> Bool {
    switch self {
    case .always: true
    case .anyOf(let modules): !selection.modules.isDisjoint(with: modules)
    }
  }
}

/// The sidebar sections, tabs, roots and toolbars a module selection shows. A tab shows while its root does (Reflect while any screen it lists does);
/// what a hidden tab pushed moves to the first tab shown, and every tab's root reaches Settings.
struct MemoirNavigationMap: Hashable, Sendable {
  let modules: ModuleSelection
  let destinations: [MemoirDestination]
  let tabs: [MemoirTab]

  init(_ modules: ModuleSelection) {
    self.modules = modules
    let destinations = MemoirDestination.allCases.filter { $0.requirement.isMet(by: modules) }
    self.destinations = destinations
    tabs = MemoirTab.allCases.filter { tab in
      tab.root.map(destinations.contains) ?? destinations.contains { $0.tab == tab }
    }
    assert(!tabs.isEmpty, "a valid selection shows a tab")
  }

  static let all = MemoirNavigationMap(.all)

  func shows(_ destination: MemoirDestination) -> Bool { destinations.contains(destination) }

  func shows(_ route: MemoirRoute) -> Bool { route.requirement.isMet(by: modules) }

  func shows(tab: MemoirTab) -> Bool { tabs.contains(tab) }

  var sections: [MemoirSection] { MemoirSection.allCases.filter { !destinations(in: $0).isEmpty } }

  func destinations(in section: MemoirSection) -> [MemoirDestination] { destinations.filter { $0.section == section } }

  var showsTabBar: Bool { tabs.count > 1 }

  var firstDestination: MemoirDestination { destinations.first ?? .settings }

  var firstTab: MemoirTab { tabs.first ?? .reflect }

  var logChoices: [MemoirLogChoice] { MemoirLogChoice.allCases.filter { shows($0.destination) } }

  func tab(of destination: MemoirDestination) -> MemoirTab {
    shows(tab: destination.tab) ? destination.tab : firstTab
  }

  func root(of tab: MemoirTab) -> MemoirDestination? { tab.root }

  /// Every destination reached from the tab's root: listed by a root that lists (`listed(in:)`), the rest from its toolbar.
  func pushed(in tab: MemoirTab) -> [MemoirDestination] {
    let root = root(of: tab)
    return destinations.filter { self.tab(of: $0) == tab && $0 != root }
  }

  var hubSections: [MemoirHubSection] { MemoirHubSection.allCases.filter { !listed(in: $0).isEmpty } }

  func listed(in section: MemoirHubSection) -> [MemoirDestination] {
    destinations.filter { $0.tab == .reflect && $0.section == section.sidebarSection }
  }

  func listed(in tab: MemoirTab) -> [MemoirDestination] {
    guard root(of: tab) == nil else { return [] }
    return hubSections.flatMap(listed(in:))
  }

  func toolbar(of tab: MemoirTab) -> [MemoirDestination] {
    let listed = listed(in: tab)
    return pushed(in: tab).filter { !listed.contains($0) && $0 != .settings } + [.settings]
  }

  func kept(_ path: [MemoirRoute]) -> [MemoirRoute] {
    guard let hidden = path.firstIndex(where: { !shows($0) }) else { return path }
    return Array(path[..<hidden])
  }

  func stack(_ path: [MemoirRoute], in tab: MemoirTab) -> [MemoirRoute] {
    let kept = kept(path)
    guard let root = root(of: tab), kept.first == .destination(root) else { return kept }
    return Array(kept.dropFirst())
  }
}
