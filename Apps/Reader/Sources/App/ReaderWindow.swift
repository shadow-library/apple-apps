import ReaderCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct ReaderWindow: View {
  let services: ReaderServices
  let location: LibraryLocationModel
  let sync: SyncRuntimes
  let opens: PendingOpens
  @State private var window: ReaderWindowServices?

  var body: some View {
    if let window {
      ReaderMainWindow(services: services, window: window, location: location, sync: sync, opens: opens)
    } else {
      Color.clear.onAppear { window = ReaderWindowServices(services: services) }
    }
  }
}

@MainActor
final class ReaderWindowServices {
  let importer: NovelImportModel
  let libraryContext: LibraryContext

  init(services: ReaderServices) {
    importer = services.importModel()
    libraryContext = services.libraryContext(importer: importer)
  }
}

struct ReaderMainWindow: View {
  let services: ReaderServices
  let window: ReaderWindowServices
  let location: LibraryLocationModel
  let sync: SyncRuntimes
  let opens: PendingOpens
  @State private var navigator = ReaderNavigator()
  @Environment(\.horizontalSizeClass) private var sizeClass
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    let hooks = ReaderHooks(services: services, window: window, navigator: navigator, location: location, sync: sync)
    Group {
      switch ReaderLayout(sizeClass: sizeClass) {
      case .tabs: ReaderTabShell(services: services, window: window, navigator: navigator, hooks: hooks)
      case .columns: ReaderColumnShell(services: services, window: window, navigator: navigator, hooks: hooks, syncs: location.syncs)
      }
    }
    .onChange(of: ReaderLayout(sizeClass: sizeClass), initial: true) { _, layout in navigator.layout = layout }
    .readerPresentation(Bindable(navigator).readerRequest, context: services.readerContext)
    .novelImporter(window.importer) { novel in navigator.openLibraryNovel(novel) }
    .task(id: opens.received) {
      while let url = opens.take() { await window.importer.open(url: url) }
    }
    .readerCovers(services.covers)
    .preferredColorScheme(services.theme.colorScheme)
    .focusedSceneValue(\.readerNavigator, navigator)
    .diagnostics(.reader(stores: services.opened.stores, sync: sync, syncs: location.syncs))
    .task { navigator.importNovel = { [importer = window.importer] in importer.choose() } }
    #if DEBUG
      .task { await ReaderUITestMode.current?.openLaunchImport(in: window.importer) }
    #endif
    .onChange(of: scenePhase, initial: true) { _, phase in
      guard phase == .active else { return }
      Task { await services.checkForUpdatesIfDue() }
    }
  }
}

@MainActor
struct ReaderHooks {
  let library: LibraryHooks
  let browse: BrowseHooks
  let search: SearchHooks
  let settings: SettingsHooks
  let openUpdatesNovel: (NovelID) -> Void

  init(services: ReaderServices, window: ReaderWindowServices, navigator: ReaderNavigator, location: LibraryLocationModel, sync: SyncRuntimes) {
    let openReader = { (novel: NovelID, anchor: ReadingAnchor?) in navigator.openReader(novel, at: anchor) }
    library = LibraryHooks(
      openReader: openReader, browseCatalog: { navigator.show(.browse) }, updates: services.updates.libraryHook { navigator.show(.updates) },
      updateBanner: { [updates = services.updates] novel in updates.banner(for: novel) })
    browse = BrowseHooks(openNovel: { navigator.openLibraryNovel($0) }, openReader: openReader)
    search = SearchHooks(openReader: openReader, openCatalogNovel: { source, novel in navigator.openCatalogNovel(source: source, novel: novel) })
    settings = SettingsHooks(
      readingDefaults: nil, syncSettings: { AnyView(ReaderSyncSettings(location: location, sync: sync)) }, openInBrowse: { navigator.browse(source: $0) },
      offersDiagnostics: true)
    openUpdatesNovel = { navigator.openLibraryNovel($0) }
  }
}

extension View {
  /// Every destination a cross-area link may push: a library novel or Storage, a catalog novel, and Updates.
  func readerDestinations(services: ReaderServices, window: ReaderWindowServices, hooks: ReaderHooks) -> some View {
    libraryDestinations(context: window.libraryContext, hooks: hooks.library)
      .browseDestinations(context: services.browseContext, hooks: hooks.browse)
      .navigationDestination(for: ReaderAppRoute.self) { route in
        switch route {
        case .updates: UpdatesView(model: services.updates, openNovel: hooks.openUpdatesNovel)
        }
      }
  }
}
