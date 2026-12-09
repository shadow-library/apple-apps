import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct MemoirSidebarShell: View {
  #if os(macOS)
    private static let syncPlacement = ToolbarItemPlacement.automatic
  #else
    private static let syncPlacement = ToolbarItemPlacement.topBarLeading
  #endif

  let context: MemoirScreenContext
  let navigator: MemoirNavigator
  @State private var isLogging = false
  @State private var presets: LogPresetsModel

  init(context: MemoirScreenContext, navigator: MemoirNavigator) {
    self.context = context
    self.navigator = navigator
    _presets = State(initialValue: LogPresetsModel(context: context))
  }

  var body: some View {
    NavigationSplitView {
      List(selection: Binding(get: { navigator.selection }, set: { if let destination = $0 { navigator.select(destination) } })) {
        ForEach(navigator.map.sections) { section in
          Section {
            ForEach(navigator.map.destinations(in: section)) { destination in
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
      .navigationTitle(Text("Memoir", tableName: "Navigation"))
      .shadowColumnWidth(.sidebar)
      .toolbar {
        ToolbarItem(placement: Self.syncPlacement) { SyncStatusIndicator().shadowBarItem() }
        if !navigator.map.logChoices.isEmpty {
          ToolbarItem { LogSomethingButton { isLogging = true }.shadowBarItem() }
        }
      }
    } detail: {
      NavigationStack(path: Bindable(navigator).detailPath) {
        MemoirDestinationView(destination: navigator.selection, context: context)
          .navigationDestination(for: MemoirRoute.self) { MemoirRouteView(route: $0, context: context) }
      }
      .id(navigator.selection)
    }
    .logSomethingSheet(isPresented: $isLogging, navigator: navigator, presets: presets)
    .shadowToastPresenter()
    .task(id: navigator.map.shows(.money)) {
      guard navigator.map.shows(.money) else { return }
      await presets.run()
    }
  }
}
