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
      List(selection: Binding(get: { navigator.selection }, set: { if let destination = $0 { navigator.select(destination) } })) {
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
      // A refused selection leaves the tapped row highlighted, so the list is drawn again from the section still shown.
      .id(navigator.leaveRequests)
      .listStyle(.sidebar)
      .tint(ShadowColor.accent)
      .navigationTitle(Text("Shadow Accrue", tableName: "Navigation"))
      .shadowColumnWidth(.sidebar)
      .toolbar {
        ToolbarItem(placement: Self.syncPlacement) { SyncStatusIndicator().shadowBarItem() }
      }
    } detail: {
      AccrueSectionStack(context: context, navigator: navigator).id(navigator.selection)
    }
    .shadowToastPresenter()
  }
}

private struct AccrueSectionStack: View {
  let context: AccrueScreenContext
  @Bindable var navigator: AccrueNavigator
  @State private var runs = SectionRuns()

  var body: some View {
    NavigationStack(path: $navigator.detailPath) {
      AccrueDestinationView(destination: navigator.selection, context: context)
        .environment(\.sectionRuns, runs)
        .navigationDestination(for: AccrueRoute.self) { AccrueRouteView(route: $0, context: context).environment(\.sectionRuns, nil) }
    }
  }
}
