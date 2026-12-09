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
  @State private var loggingTab: MemoirTab?
  @State private var presets: LogPresetsModel
  @State private var toasts = ShadowToastCenter()

  init(context: MemoirScreenContext, navigator: MemoirNavigator) {
    self.context = context
    self.navigator = navigator
    _presets = State(initialValue: LogPresetsModel(context: context))
  }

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
    .task(id: navigator.map.shows(.money)) {
      guard navigator.map.shows(.money) else { return }
      await presets.run()
    }
  }

  /// Per tab rather than around the tab view, so a toast sits above the tab bar instead of covering it. Log stays with the tab that opened it, so a tab
  /// change while it is up (a command, a module change) neither strands it nor presents it again over its own dismissal.
  private func stack(of tab: MemoirTab) -> some View {
    NavigationStack(path: Binding(get: { navigator.paths[tab] ?? [] }, set: { navigator.paths[tab] = $0 })) {
      root(of: tab)
        .navigationDestination(for: MemoirRoute.self) { MemoirRouteView(route: $0, context: context) }
    }
    .logSomethingSheet(isPresented: Binding(get: { loggingTab == tab }, set: { if !$0, loggingTab == tab { loggingTab = nil } }), navigator: navigator, presets: presets)
    .shadowToastPresenter(toasts)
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
        ToolbarItem(placement: Self.logPlacement) { LogSomethingButton { loggingTab = tab }.shadowBarItem() }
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
