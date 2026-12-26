import ReaderCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct ReaderTabShell: View {
  let services: ReaderServices
  let window: ReaderWindowServices
  @Bindable var navigator: ReaderNavigator
  let hooks: ReaderHooks

  var body: some View {
    TabView(selection: $navigator.tab) {
      ForEach(ReaderSection.tabs) { section in
        Tab(value: section) {
          stack(of: section).tabBarIdentifiers(ReaderSection.tabs.map { AppAccessibilityID.tab($0.rawValue) })
        } label: {
          Label(title: { Text(section.title) }, icon: { Image(systemName: section.systemImage) })
        }
        .accessibilityIdentifier(AppAccessibilityID.tab(section.rawValue))
      }
    }
  }

  @ViewBuilder
  private func stack(of section: ReaderSection) -> some View {
    switch section {
    case .library, .updates:
      NavigationStack(path: $navigator.libraryPath) {
        LibraryView(context: window.libraryContext, hooks: hooks.library) { navigator.open($0) }
          .readerDestinations(services: services, window: window, hooks: hooks)
      }
    case .browse:
      NavigationStack(path: $navigator.browsePath) {
        BrowseView(context: services.browseContext, hooks: hooks.browse, source: navigator.browseSource) { navigator.open($0) }
          .id(navigator.browseSource)
          .readerDestinations(services: services, window: window, hooks: hooks)
      }
    case .search:
      NavigationStack(path: $navigator.searchPath) {
        SearchView(context: services.searchContext, hooks: hooks.search)
          .readerDestinations(services: services, window: window, hooks: hooks)
      }
    case .settings:
      NavigationStack(path: $navigator.settingsPath) {
        SettingsView(model: window.settings, hooks: hooks.settings) { navigator.open($0) }
          .readerDestinations(services: services, window: window, hooks: hooks)
      }
    }
  }
}

struct ReaderColumnShell: View {
  let services: ReaderServices
  let window: ReaderWindowServices
  @Bindable var navigator: ReaderNavigator
  let hooks: ReaderHooks
  let syncs: Bool

  var body: some View {
    NavigationSplitView {
      List(selection: Binding(get: { navigator.section }, set: { if let section = $0 { navigator.show(section) } })) {
        ForEach(ReaderSection.allCases) { section in
          ShadowSidebarLabel(Text(section.title), systemImage: section.systemImage, badge: badge(of: section))
            .tag(section)
            .accessibilityIdentifier(AppAccessibilityID.sidebarRow(section.rawValue))
        }
      }
      .listStyle(.sidebar)
      .tint(ShadowColor.accent)
      .navigationTitle(Text("Shadow Reader", tableName: "App"))
      .shadowColumnWidth(.sidebar)
      .toolbar {
        if syncs { ToolbarItem { SyncStatusIndicator().shadowBarItem() } }
      }
      .accessibilityIdentifier(AppAccessibilityID.sidebar)
    } content: {
      content(of: navigator.section)
    } detail: {
      NavigationStack(path: $navigator.detailPath) {
        ReaderDetailPlaceholder(section: navigator.section)
          .readerDestinations(services: services, window: window, hooks: hooks)
      }
    }
  }

  private func badge(of section: ReaderSection) -> ShadowSidebarBadge? {
    guard section == .updates, services.updates.availableCount > 0 else { return nil }
    return .count(services.updates.availableCount)
  }

  @ViewBuilder
  private func content(of section: ReaderSection) -> some View {
    switch section {
    case .library:
      LibraryView(context: window.libraryContext, hooks: hooks.library) { navigator.open($0) }
    case .updates:
      UpdatesView(model: services.updates, openNovel: hooks.openUpdatesNovel)
    case .browse:
      BrowseView(context: services.browseContext, hooks: hooks.browse, source: navigator.browseSource) { navigator.open($0) }
        .id(navigator.browseSource)
    case .search:
      SearchView(context: services.searchContext, hooks: hooks.search)
    case .settings:
      SettingsView(model: window.settings, hooks: hooks.settings) { navigator.open($0) }
    }
  }
}

struct ReaderDetailPlaceholder: View {
  let section: ReaderSection

  var body: some View {
    ShadowContentUnavailable(message, systemImage: section.systemImage, identifier: AppAccessibilityID.detailPlaceholder) {}
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(ShadowColor.surfaceApp)
  }

  private var message: Text {
    switch section {
    case .library, .updates: Text("Choose a novel", tableName: "App")
    case .browse: Text("Choose a novel from a catalog", tableName: "App")
    case .search: Text("Choose a result", tableName: "App")
    case .settings: Text("Choose a setting", tableName: "App")
    }
  }
}
