import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// One window onto the open workspace: its shell for the width it has, and everything that must exist once in each window.
struct FolioWindow: View {
  let services: FolioServices
  let incoming: IncomingFiles
  let mark: WindowMark
  /// The place a window of its own was opened for; nil for a main window, which keeps its place in the scene's storage.
  let place: FolioPlace?
  @State private var model = FolioWindowModel()
  @SceneStorage(FolioPlace.storageKey) private var stored: String?
  @Environment(\.horizontalSizeClass) private var sizeClass
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    let navigator = model.navigator
    Group {
      switch layout {
      case .tabs: FolioTabShell(navigator: navigator)
      case .columns: FolioColumnShell(navigator: navigator, showsSidebar: place == nil)
      }
    }
    .onChange(of: layout, initial: true) { _, layout in navigator.layout = layout }
    .commandPalette(isPresented: Bindable(navigator).isPaletteShown)
    .presents(model, services: services, onDismiss: takeFiles)
    .syncSettingsSection { MissingFilesSection(services: services) }
    .focusedSceneValue(\.folioWindow, model)
    .diagnostics(.folio(services))
    .task(id: incoming.arrivals) { takeFiles() }
    .onAppear {
      restore()
      arrive()
    }
    // It changes only when the workspace it was in has gone, which a window in the background may hear of after it has the new one.
    .onChange(of: place) { restore() }
    .onChange(of: services.arrival) { arrive() }
    .onChange(of: navigator.place) { _, place in if self.place == nil { stored = place.text } }
    .onChange(of: scenePhase, initial: true) { _, phase in
      guard phase == .active else { return }
      services.day.refresh()
      services.upkeep.runIfDue()
      services.backups.runIfDue()
    }
    .onChange(of: services.day.today) { services.backups.runIfDue() }
  }

  private var layout: FolioLayout { sizeClass == .compact ? .tabs : .columns }

  /// Files that arrive over another sheet wait until it has gone.
  private func takeFiles() {
    guard model.navigator.sheet == nil else { return }
    model.importFiles(incoming.take(in: mark))
  }

  private func restore() {
    guard let place = place ?? stored.flatMap(FolioPlace.init(text:)) else { return }
    model.navigator.restore(root: place, path: [])
  }

  /// Also in a window that was open on the place already, which then only comes to the front, and may show something else by now.
  private func arrive() {
    guard let arrival = services.arrival, arrival.place == place else { return }
    services.arrival = nil
    if model.navigator.place != arrival.place { model.navigator.open(arrival.place) }
    model.navigator.point(to: arrival.focus.block, on: arrival.focus.page)
  }
}

struct FolioTabShell: View {
  @Bindable var navigator: FolioNavigator
  @Environment(FolioWindowModel.self) private var window

  var body: some View {
    TabView(selection: Binding(get: { navigator.tab }, set: { navigator.choose(tab: $0) })) {
      ForEach(FolioTab.allCases) { tab in
        Tab(value: tab) {
          NavigationStack(path: path(of: tab)) {
            FolioPlaceView(place: tab.root).folioDestinations()
          }
          .shadowToastPresenter(window.toasts)
          .tabBarIdentifiers(FolioTab.allCases.map { AppAccessibilityID.tab($0.rawValue) })
        } label: {
          Label(title: { Text(tab.title) }, icon: { Image(systemName: tab.systemImage) })
        }
        .accessibilityIdentifier(AppAccessibilityID.tab(tab.rawValue))
      }
    }
  }

  private func path(of tab: FolioTab) -> Binding<[FolioPlace]> {
    Binding(get: { navigator.paths[tab] ?? [] }, set: { navigator.paths[tab] = $0 })
  }
}

struct FolioColumnShell: View {
  @Bindable var navigator: FolioNavigator
  let showsSidebar: Bool
  @Environment(FolioWindowModel.self) private var window
  @State private var columns = NavigationSplitViewVisibility.automatic

  var body: some View {
    Group {
      if Self.hidesSidebarForGood, !showsSidebar { detail } else { split }
    }
    .shadowToastPresenter(window.toasts)
  }

  private var split: some View {
    NavigationSplitView(columnVisibility: $columns) {
      WorkspaceSidebar()
        .shadowColumnWidth(.sidebar)
        .toolbar {
          ToolbarItem { SyncStatusIndicator().shadowBarItem() }
        }
        .accessibilityIdentifier(AppAccessibilityID.sidebar)
    } detail: {
      detail
    }
    .onAppear { if !showsSidebar { columns = .detailOnly } }
  }

  private var detail: some View {
    NavigationStack(path: $navigator.path) {
      FolioPlaceView(place: navigator.root)
        .folioDestinations()
        .onAppear { navigator.consumePending(for: navigator.root) }
        .task { [root = navigator.root] in await navigator.roots.run(root) }
    }
    .id(DetailStack(root: navigator.root, number: navigator.roots.stack))
  }

  /// On the Mac a split view keeps the toolbar of a closed sidebar, as a button that shows it and an overflow menu.
  private static var hidesSidebarForGood: Bool {
    #if os(macOS)
      true
    #else
      false
    #endif
  }
}

private struct DetailStack: Hashable {
  let root: FolioPlace
  let number: Int
}

/// The screen of each place.
struct FolioPlaceView: View {
  let place: FolioPlace

  var body: some View {
    switch place {
    case .home: HomeScreen()
    case .page(let page): PageScreen(page: page).id(page)
    case .tag(let tag): TagScreen(tag: tag).id(tag)
    case .search: SearchScreen()
    case .templates: TemplatesScreen()
    case .template(let template): TemplateScreen(template: template).id(template)
    case .conflicts: ConflictsScreen()
    case .trash: TrashScreen()
    case .settings: SettingsScreen()
    case .settingsPage(let page): SettingsPageView(page: page)
    }
  }
}

extension View {
  func folioDestinations() -> some View {
    navigationDestination(for: FolioPlace.self) { FolioPlaceView(place: $0) }
  }

  /// What a window model asks for: its sheets, and the alert that says why something did not happen. `onDismiss` is called whenever one of the sheets has closed.
  func presents(_ model: FolioWindowModel, services: FolioServices, onDismiss: @escaping () -> Void = {}) -> some View {
    modifier(WindowPresentation(model: model, services: services, onDismiss: onDismiss))
  }
}

private struct WindowPresentation: ViewModifier {
  let model: FolioWindowModel
  let services: FolioServices
  let onDismiss: () -> Void

  func body(content: Content) -> some View {
    let navigator = model.navigator
    content
      .sheet(item: Bindable(navigator).sheet, onDismiss: onDismiss) { sheet in
        FolioSheetView(sheet: sheet).environment(services).environment(model).environment(navigator).shadowTheme()
      }
      .shadowAlert(
        Text(verbatim: model.failure?.headline ?? ""), isPresented: Binding(get: { model.failure != nil }, set: { if !$0 { model.failure = nil } }), presenting: model.failure
      ) { _ in
        Button(role: .cancel) {
        } label: {
          Text("OK", tableName: "App")
        }
        .accessibilityIdentifier(AppAccessibilityID.failureOK)
      } message: { failure in
        if let detail = failure.detail { Text(verbatim: detail) }
      }
      .environment(model)
      .environment(navigator)
  }
}
