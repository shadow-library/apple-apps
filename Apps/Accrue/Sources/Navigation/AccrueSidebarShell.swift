import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct AccrueSidebarShell: View {
  #if os(macOS)
    private static let syncPlacement = ToolbarItemPlacement.automatic
  #else
    private static let syncPlacement = ToolbarItemPlacement.topBarLeading
  #endif

  let context: AccrueScreenContext
  @Bindable var navigator: AccrueNavigator

  var body: some View {
    NavigationSplitView {
      List(selection: Binding(get: { navigator.selection }, set: { if let destination = $0 { navigator.selection = destination } })) {
        ForEach(AccrueSection.allCases) { section in
          Section {
            ForEach(AccrueDestination.destinations(in: section)) { destination in
              ShadowSidebarLabel(Text(destination.title), systemImage: destination.systemImage)
                .tag(destination)
                .accessibilityIdentifier(NavigationAccessibilityID.sidebarRow(destination.rawValue))
            }
          } header: {
            if let title = section.title { ShadowSidebarHeader(Text(title)) }
          }
        }
      }
      .listStyle(.sidebar)
      .navigationTitle(Text("Shadow Accrue", tableName: "Navigation"))
      .shadowColumnWidth(.sidebar)
      .toolbar {
        ToolbarItem(placement: Self.syncPlacement) { SyncStatusIndicator().shadowBarItem() }
      }
    } detail: {
      NavigationStack(path: $navigator.detailPath) {
        AccrueDestinationView(destination: navigator.selection, context: context)
          .navigationDestination(for: AccrueRoute.self) { AccrueRouteView(route: $0, context: context) }
      }
      .id(navigator.selection)
    }
    .shadowToastPresenter()
  }
}
