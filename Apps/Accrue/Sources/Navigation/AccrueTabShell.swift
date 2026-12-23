import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct AccrueTabShell: View {
  #if os(macOS)
    private static let syncPlacement = ToolbarItemPlacement.automatic
  #else
    private static let syncPlacement = ToolbarItemPlacement.topBarLeading
  #endif

  let context: AccrueScreenContext
  let navigator: AccrueNavigator
  /// One per tab: a toast sits above the tab bar of the tab it was shown in, and no other tab repeats it.
  @State private var toasts = Dictionary(uniqueKeysWithValues: AccrueTab.allCases.map { ($0, ShadowToastCenter()) })
  @State private var quickAdd: QuickAddModel

  init(context: AccrueScreenContext, navigator: AccrueNavigator) {
    self.context = context
    self.navigator = navigator
    _quickAdd = State(initialValue: QuickAddModel(context: context))
  }

  var body: some View {
    TabView(selection: Binding(get: { navigator.tab }, set: { navigator.choose(tab: $0) })) {
      ForEach(AccrueTab.allCases) { tab in
        Tab(value: tab) {
          stack(of: tab).tabBarIdentifiers(AccrueTab.allCases.map { NavigationAccessibilityID.tab($0.rawValue) })
        } label: {
          Label(title: { Text(tab.root.title) }, icon: { Image(systemName: tab.root.systemImage) })
        }
        .accessibilityIdentifier(NavigationAccessibilityID.tab(tab.rawValue))
      }
    }
    .task { await quickAdd.run() }
  }

  @ViewBuilder
  private func stack(of tab: AccrueTab) -> some View {
    let stack = navigation(of: tab)
    if let center = toasts[tab] { stack.shadowToastPresenter(center) } else { stack }
  }

  private func navigation(of tab: AccrueTab) -> some View {
    NavigationStack(path: Binding(get: { navigator.paths[tab] ?? [] }, set: { navigator.paths[tab] = $0 })) {
      root(of: tab)
        .toolbar {
          ToolbarItem(placement: Self.syncPlacement) { SyncStatusIndicator().shadowBarItem() }
          if tab == .overview {
            ToolbarItem { link(to: .ask).shadowBarItem() }
            ToolbarItem { link(to: .settings).shadowBarItem() }
          }
        }
        .navigationDestination(for: AccrueRoute.self) { AccrueRouteView(route: $0, context: context).hidesTabBar() }
    }
  }

  /// Expenses are added where they are looked at; the other tabs have an Add of their own.
  @ViewBuilder
  private func root(of tab: AccrueTab) -> some View {
    let root = AccrueDestinationView(destination: tab.root, context: context)
    switch tab {
    case .overview, .expenses: root.quickAdd(quickAdd, navigator: navigator, toasts: toasts[tab])
    case .budgets, .subscriptions, .savings: root
    }
  }

  private func link(to destination: AccrueDestination) -> some View {
    Button {
      navigator.push(.destination(destination))
    } label: {
      Label(title: { Text(destination.title) }, icon: { Image(systemName: destination.systemImage) })
    }
    .accessibilityIdentifier(NavigationAccessibilityID.toolbarLink(destination.rawValue))
  }
}

extension View {
  /// The tab bar belongs to the tabs' roots: a pushed screen takes the whole height and is left by going back.
  fileprivate func hidesTabBar() -> some View {
    #if os(iOS)
      toolbarVisibility(.hidden, for: .tabBar)
    #else
      self
    #endif
  }
}
