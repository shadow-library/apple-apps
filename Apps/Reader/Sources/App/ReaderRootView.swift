import SwiftUI

struct ReaderRootView: View {
  @State private var selection = ReaderTab.library

  var body: some View {
    TabView(selection: $selection) {
      ForEach(ReaderTab.allCases) { tab in
        Tab(value: tab) {
          NavigationStack { content(of: tab) }
        } label: {
          Label(title: { Text(tab.title, tableName: "App") }, icon: { Image(systemName: tab.systemImage) })
        }
        .accessibilityIdentifier(AppAccessibilityID.tab(tab.rawValue))
      }
    }
    .accessibilityIdentifier(AppAccessibilityID.root)
  }

  @ViewBuilder
  private func content(of tab: ReaderTab) -> some View {
    switch tab {
    case .library: LibraryPlaceholderView()
    case .browse: BrowsePlaceholderView()
    case .search: SearchPlaceholderView()
    case .settings: SettingsPlaceholderView()
    }
  }
}

#Preview {
  ReaderRootView()
}
