import Observation
import SwiftUI

@MainActor
@Observable
final class CatalogModel {
  let launch: CatalogLaunchConfiguration
  var selection: CatalogPage?
  var demo: CatalogComponent?
  var appearance: CatalogAppearance {
    didSet {
      if !launch.isAutomated { defaults.set(appearance.rawValue, forKey: CatalogAppearance.defaultsKey) }
    }
  }
  var columnVisibility: NavigationSplitViewVisibility
  private let defaults: UserDefaults
  private var hasOpenedLaunchPage = false

  init(launch: CatalogLaunchConfiguration, defaults: UserDefaults = .standard) {
    self.launch = launch
    self.defaults = defaults
    let saved = launch.isAutomated ? nil : defaults.string(forKey: CatalogAppearance.defaultsKey).flatMap(CatalogAppearance.init(rawValue:))
    appearance = launch.appearance ?? saved ?? .system
    columnVisibility = Self.columnVisibility(for: launch.page)
  }

  // An iPad held upright hides the list under `.automatic`, which leaves an empty page with nothing to choose.
  private static func columnVisibility(for page: CatalogPage?) -> NavigationSplitViewVisibility {
    guard let page else { return .doubleColumn }
    return page.layout == .fullBleed ? .automatic : .detailOnly
  }

  var sidebarSelection: CatalogPage? {
    get { selection }
    set { open(newValue) }
  }

  func open(_ page: CatalogPage?) {
    guard case .component(let component) = page, component.layout == .fullBleed else {
      selection = page
      return
    }
    demo = component
  }

  func closeDemo() {
    demo = nil
  }

  // A compact NavigationSplitView that is built with its detail already pushed never shows a List's large title; pushing after
  // the first layout pass behaves like a tap in the sidebar.
  func openLaunchPage() {
    guard !hasOpenedLaunchPage else { return }
    hasOpenedLaunchPage = true
    open(launch.page)
  }
}
