import Foundation
import Observation
import ReaderCore
import ShadowAppShell
import ShadowSync
import ShadowSyncRuntime
import SwiftUI

/// Everything the windows of one open library share, built once per library: the core's facades over its two stores, one update engine and one catalog
/// service with this process's seams, and the contexts each area takes. A window adds only its own import (`ReaderWindowServices`), so a review sheet
/// shows in the window that opened the file. A library opened in its place gets new services, and the windows rebuild.
@MainActor
final class ReaderServices {
  let opened: ReaderOpenedLibrary
  let seams: ReaderSeams
  let library: ReaderLibrary
  let content: ContentReads
  let engine: UpdateEngine
  let catalog: CatalogService
  let fetcher: CatalogContentFetcher
  let covers: CoverRepository
  let updates: UpdatesModel
  let scheduler: UpdateScheduler
  let settings: LibrarySettingsStore
  let readerPreferences: ReaderPreferences
  let recentSearches: RecentSearches
  let theme: AppThemeModel
  let sweeper: LibrarySweeper
  private let indexer: ChapterIndexer
  private let searchIndex: ChapterTextIndexMaintenance
  private let libraryPreferences: LibraryPreferences
  private var running: Task<Void, Never>?
  let storageContext: StorageContext
  let readerContext: ReaderContext
  let browseContext: BrowseContext
  let searchContext: SearchContext
  let settingsContext: SettingsContext

  init(
    opened: ReaderOpenedLibrary, seams: ReaderSeams, syncedBlob: SyncedBlobFetch?, defaults: UserDefaults, device: DeviceID, clock: @escaping LibraryClock = { Date() }
  ) {
    let stores = opened.stores
    self.opened = opened
    self.seams = seams
    let presence = ContentStorePresence(stores: stores)
    library = ReaderLibrary(stores: stores, device: device, clock: clock, presence: presence, ordering: presence)
    content = ContentReads(stores: stores)
    let mirror = CatalogMirror(store: stores.content)
    engine = UpdateEngine(
      stores: stores, mirror: mirror, directory: Self.downloadsDirectory(in: opened), transport: seams.transport,
      downloads: seams.downloads, credentials: seams.credentials, space: seams.space, clock: clock)
    let transport = seams.transport
    catalog = CatalogService(
      stores: stores, writes: library.writes, mirror: mirror, credentials: seams.credentials, updates: engine,
      makeClient: { source, url, credentials throws(CatalogError) in
        try CatalogClient(source: source, url: url, transport: transport, credentials: credentials, clock: clock)
      })
    let index = ChapterTextIndex(stores: stores)
    let indexer = ChapterIndexer(index: index)
    self.indexer = indexer
    let updateIndexing = SearchIndexingUpdateSideEffects(indexer: indexer, reads: content)
    fetcher = CatalogContentFetcher(service: catalog, updates: engine, sideEffects: updateIndexing)
    covers = CoverRepository(supplied: ContentCoverImages(reads: content, fetchThumbnail: syncedBlob), catalog: CatalogCoverSource(service: catalog), disk: seams.coverDisk)
    updates = UpdatesModel(service: engine, library: library, sideEffects: updateIndexing, conditions: seams.conditions)
    settings = LibrarySettingsStore(stores: stores, writes: library.writes)
    scheduler = UpdateScheduler(updates: updates, settings: settings, conditions: seams.conditions, notifier: seams.notifier, library: library.reads)
    readerPreferences = ReaderPreferences(defaults: defaults)
    recentSearches = RecentSearches(defaults: defaults)
    theme = AppThemeModel(settings: settings)
    let searchIndex = ChapterTextIndexMaintenance(index: index)
    self.searchIndex = searchIndex
    libraryPreferences = LibraryPreferences(defaults: defaults)
    storageContext = StorageContext(
      reads: library.reads, content: content, downloads: DownloadRemover(stores: stores, searchIndex: searchIndex), searchIndex: searchIndex, covers: covers)
    readerContext = ReaderContext(library: library, content: content, preferences: readerPreferences, clock: clock)
    browseContext = BrowseContext(catalog: catalog, library: library, fetcher: fetcher, conditions: seams.conditions, settings: settings)
    searchContext = SearchContext(
      library: LibrarySearch(stores: stores), index: ChapterTextIndexing(index: index, reads: content), catalogs: catalog, recent: recentSearches)
    settingsContext = SettingsContext(settings: settings, catalog: catalog, library: library, notifier: seams.notifier, storage: storageContext)
    let preferences = readerPreferences
    let covers = covers
    sweeper = LibrarySweeper(
      stores: stores, mirror: mirror, updates: engine, credentials: seams.credentials,
      forgetNovel: { novel in
        preferences.forget(novel)
        covers.forget(novel)
      })
  }

  nonisolated static func downloadsDirectory(in opened: ReaderOpenedLibrary) -> URL {
    opened.workDirectory.appending(path: "Downloads", directoryHint: .isDirectory)
  }

  func start() {
    guard running == nil else { return }
    let (updates, theme, sweeper, covers, stores) = (updates, theme, sweeper, covers, opened.stores)
    running = Task {
      async let listing: Void = updates.observe()
      async let theming: Void = theme.observe()
      async let sweeping: Void = sweeper.follow()
      async let covering: Void = covers.follow(stores.content)
      _ = await (listing, theming, sweeping, covering)
    }
  }

  func stop() {
    running?.cancel()
    running = nil
  }

  func importModel() -> NovelImportModel {
    NovelImportModel(importer: seams.importer(opened.stores), sideEffects: SearchIndexingSideEffects(indexer: indexer, reads: content))
  }

  func libraryContext(importer: NovelImportModel) -> LibraryContext {
    LibraryContext(
      library: library, content: content, downloads: storageContext.downloads, searchIndex: searchIndex, fetcher: fetcher, importer: importer,
      preferences: libraryPreferences, covers: covers)
  }

  func checkForUpdatesIfDue() async {
    guard seams.schedulesUpdates else { return }
    await scheduler.runIfDue()
  }
}

@MainActor
@Observable
final class AppThemeModel {
  private(set) var theme = AppTheme.system
  @ObservationIgnored private let settings: any ReaderSettingsStore

  init(settings: any ReaderSettingsStore) {
    self.settings = settings
  }

  var colorScheme: ColorScheme? {
    switch theme {
    case .system: nil
    case .light: .light
    case .dark: .dark
    }
  }

  func observe() async {
    do {
      for try await record in settings.observe() {
        guard case .known(let chosen) = record?.appTheme else {
          theme = .system
          continue
        }
        theme = chosen
      }
    } catch {
      theme = .system
    }
  }
}

/// The delegate opens services when the library opens, so no view body starts one; every window reads the same set.
@MainActor
@Observable
final class ReaderServicesCache {
  private(set) var active: ReaderServices?
  @ObservationIgnored private let make: (ReaderOpenedLibrary) -> ReaderServices

  init(make: @escaping (ReaderOpenedLibrary) -> ReaderServices) {
    self.make = make
  }

  static func live(sync: SyncRuntimes) -> ReaderServicesCache {
    ReaderServicesCache { opened in
      let defaults = AppDefaults.suite(for: .reader)
      return ReaderServices(
        opened: opened, seams: .live(), syncedBlob: syncedBlobs(sync), defaults: defaults, device: ReaderDevice.identity(in: defaults))
    }
  }

  func services(for opened: ReaderOpenedLibrary) -> ReaderServices? {
    guard let active, active.opened.stores.main === opened.stores.main else { return nil }
    return active
  }

  func open(_ opened: ReaderOpenedLibrary) {
    guard services(for: opened) == nil else { return }
    active?.stop()
    let services = make(opened)
    services.start()
    active = services
  }

  func close() {
    active?.stop()
    active = nil
  }
}

/// A main-store blob this device does not hold yet (a work's cover thumbnail), through the primary runtime; nil while sync is not running here.
typealias SyncedBlobFetch = @Sendable (BlobID) async -> Data?

func syncedBlobs(_ sync: SyncRuntimes) -> SyncedBlobFetch {
  { id in
    guard let runtime = await MainActor.run(body: { sync.runtime }) else { return nil }
    guard let url = try? await runtime.fetchBlob(id) else { return nil }
    return try? Data(contentsOf: url)
  }
}
