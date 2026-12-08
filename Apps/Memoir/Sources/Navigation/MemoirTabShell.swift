import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// The tab bar with the tabs the modules show; a lone tab is its stack without a bar. Every root's toolbar offers Log and Settings.
struct MemoirTabShell: View {
  #if os(macOS)
    private static let syncPlacement = ToolbarItemPlacement.automatic
    private static let logPlacement = ToolbarItemPlacement.automatic
  #else
    private static let syncPlacement = ToolbarItemPlacement.topBarLeading
    private static let logPlacement = ToolbarItemPlacement.topBarLeading
  #endif

  let context: MemoirScreenContext
  @Bindable var navigator: MemoirNavigator
  @State private var isLogging = false

  var body: some View {
    Group {
      if navigator.map.showsTabBar {
        TabView(selection: Binding(get: { navigator.tab }, set: { navigator.choose(tab: $0) })) {
          ForEach(navigator.map.tabs) { tab in
            Tab(value: tab) {
              stack(of: tab).tabBarIdentifiers(navigator.map.tabs.map { NavigationAccessibilityID.tab($0.rawValue) })
            } label: {
              Label(title: { Text(tab.title) }, icon: { Image(systemName: tab.systemImage) })
            }
            .accessibilityIdentifier(NavigationAccessibilityID.tab(tab.rawValue))
          }
        }
      } else {
        stack(of: navigator.tab)
      }
    }
    .logSomethingSheet(isPresented: $isLogging, navigator: navigator)
  }

  private func stack(of tab: MemoirTab) -> some View {
    NavigationStack(path: Binding(get: { navigator.paths[tab] ?? [] }, set: { navigator.paths[tab] = $0 })) {
      root(of: tab)
        .navigationDestination(for: MemoirRoute.self) { MemoirRouteView(route: $0, context: context) }
    }
  }

  private func root(of tab: MemoirTab) -> some View {
    Group {
      if let destination = navigator.map.root(of: tab) {
        MemoirDestinationView(destination: destination, context: context)
      } else {
        ReflectHub(map: navigator.map)
      }
    }
    .toolbar {
      if !navigator.map.logChoices.isEmpty {
        ToolbarItem(placement: Self.logPlacement) { LogSomethingButton { isLogging = true }.shadowBarItem() }
      }
      ForEach(navigator.map.toolbar(of: tab)) { destination in
        ToolbarItem { link(to: destination, in: tab).shadowBarItem() }
      }
    }
    .toolbar {
      ToolbarItem(placement: Self.syncPlacement) { SyncStatusIndicator().shadowBarItem() }
    }
  }

  private func link(to destination: MemoirDestination, in tab: MemoirTab) -> some View {
    Button {
      navigator.push(destination, in: tab)
    } label: {
      Label(title: { Text(destination.title) }, icon: { Image(systemName: destination.systemImage) })
    }
    .accessibilityIdentifier(NavigationAccessibilityID.toolbarLink(destination.rawValue))
  }
}
