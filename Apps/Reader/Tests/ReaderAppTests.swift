import Foundation
import ReaderCore
import ShadowAppShell
import ShadowCore
import ShadowStore
import SwiftUI
import Synchronization
import Testing

@testable import Reader

@Suite("AppAccessibilityID", TestTimeLimit.quick)
struct AppAccessibilityIDTests {
  @Test("should list every id once, each under reader.app with at least four segments")
  func shouldListEveryIDOnce() {
    let ids = AppAccessibilityID.fixed
    #expect(Set(ids).count == ids.count)
    for id in ids {
      #expect(id.hasPrefix("reader.app."))
      #expect(id.split(separator: ".").count >= 4)
    }
  }

  @Test("should name tabs and sidebar rows by the sections the app shows")
  func shouldNameRowsBySection() {
    #expect(AppAccessibilityID.sectionKeys == ReaderSection.allCases.map(\.rawValue))
    #expect(AppAccessibilityID.tabKeys == ReaderSection.tabs.map(\.rawValue))
    #expect(AppAccessibilityID.tab("library") == "reader.app.root.tab.row.library")
    #expect(AppAccessibilityID.sidebarRow("updates") == "reader.app.root.sidebar.row.updates")
  }
}

@Suite("ReaderNavigator", TestTimeLimit.quick)
@MainActor
struct ReaderNavigatorTests {
  private static let novel = NovelID("the-glass-stair")!

  @Test("should open Updates on the Library tab's stack when the window shows tabs")
  func shouldPushUpdatesInTabs() {
    let navigator = ReaderNavigator()
    navigator.section = .search
    navigator.show(.updates)
    #expect(navigator.section == .library)
    #expect(navigator.libraryPath.count == 1)
  }

  @Test("should select Updates in the sidebar when the window shows columns")
  func shouldSelectUpdatesInColumns() {
    let navigator = ReaderNavigator()
    navigator.layout = .columns
    navigator.show(.updates)
    #expect(navigator.section == .updates)
    #expect(navigator.libraryPath.isEmpty)
  }

  @Test("should push a page onto the stack of the tab showing")
  func shouldPushOntoTheTabShowing() {
    let navigator = ReaderNavigator()
    navigator.tab = .browse
    navigator.open(BrowseRoute.novel(source: UUID(), novel: Self.novel))
    navigator.push(LibraryRoute.novel(Self.novel))
    #expect(navigator.browsePath.count == 2)
    navigator.tab = .settings
    navigator.open(SettingsRoute.sources)
    navigator.push(SettingsRoute.source(UUID()))
    #expect(navigator.settingsPath.count == 2)
    #expect(navigator.browsePath.count == 2)
  }

  @Test("should show an imported novel in the library when it was imported from Settings", arguments: [ReaderLayout.tabs, .columns])
  func shouldShowTheImportedNovel(layout: ReaderLayout) {
    let navigator = ReaderNavigator()
    navigator.layout = layout
    navigator.section = .settings
    navigator.open(SettingsRoute.sources)
    navigator.openImported(Self.novel)
    #expect(navigator.section == .library)
    #expect((layout == .tabs ? navigator.libraryPath : navigator.detailPath) == NavigationPath([LibraryRoute.novel(Self.novel)]))
  }

  @Test("should replace the detail column from a section's first screen, push from a page, and clear it with the section")
  func shouldOwnTheDetailColumn() {
    let navigator = ReaderNavigator()
    navigator.layout = .columns
    navigator.open(LibraryRoute.novel(Self.novel))
    navigator.open(LibraryRoute.storage)
    #expect(navigator.detailPath == NavigationPath([LibraryRoute.storage]))
    navigator.show(.settings)
    #expect(navigator.detailPath.isEmpty)
    navigator.open(SettingsRoute.sources)
    navigator.push(SettingsRoute.source(UUID()))
    #expect(navigator.detailPath.count == 2)
    navigator.show(.search)
    #expect(navigator.detailPath.isEmpty)
  }

  @Test("should open Browse on a source from a fresh stack", arguments: [ReaderLayout.tabs, .columns])
  func shouldBrowseASource(layout: ReaderLayout) {
    let navigator = ReaderNavigator()
    let source = UUID()
    navigator.layout = layout
    navigator.section = .browse
    navigator.open(BrowseRoute.novel(source: source, novel: Self.novel))
    navigator.browse(source: source)
    #expect(navigator.section == .browse)
    #expect(navigator.browseSource == source)
    #expect(navigator.browsePath.isEmpty)
    #expect(navigator.detailPath.isEmpty)
  }

  @Test("should open a catalog's page in Settings over the list of catalogs", arguments: [ReaderLayout.tabs, .columns])
  func shouldOpenASource(layout: ReaderLayout) {
    let navigator = ReaderNavigator()
    let source = UUID()
    navigator.layout = layout
    navigator.section = .browse
    navigator.openSource(source)
    #expect(navigator.section == .settings)
    #expect((layout == .tabs ? navigator.settingsPath : navigator.detailPath) == NavigationPath([SettingsRoute.sources, .source(source)]))
  }

  @Test("should ask the reader to open a novel at an anchor")
  func shouldOpenTheReader() {
    let navigator = ReaderNavigator()
    navigator.openReader(Self.novel, at: nil, highlighting: "glass stair")
    #expect(navigator.readerRequest?.novel == Self.novel)
    #expect(navigator.readerRequest?.highlight == "glass stair")
  }

  @Test("should show tabs only in a compact width")
  func shouldChooseTheLayoutBySizeClass() {
    #expect(ReaderLayout(sizeClass: .compact) == .tabs)
    #expect(ReaderLayout(sizeClass: .regular) == .columns)
    #expect(ReaderLayout(sizeClass: nil) == .columns)
  }
}

@Suite("LibraryLocation", TestTimeLimit.quick)
@MainActor
struct LibraryLocationTests {
  private func suite() throws -> (UserDefaults, String) {
    let name = "com.shadow.apps.reader.tests.\(UUID().uuidString)"
    guard let defaults = UserDefaults(suiteName: name) else { throw LibraryFixtureError() }
    return (defaults, name)
  }

  @Test("should keep this device's answer and read nothing it does not know")
  func shouldKeepTheAnswer() throws {
    let (defaults, name) = try suite()
    defer { defaults.removePersistentDomain(forName: name) }
    let store = LibraryLocationStore { defaults }
    #expect(store.load() == nil)
    store.save(.thisDevice)
    #expect(store.load() == .thisDevice)
    store.save(.synced)
    #expect(store.load() == .synced)
    defaults.set("elsewhere", forKey: LibraryLocationStore.key)
    #expect(store.load() == nil)
  }

  @Test("should sync only once syncing is chosen, and say so to whoever waits on the choice")
  func shouldSyncOnlyForICloud() throws {
    let (defaults, name) = try suite()
    defer { defaults.removePersistentDomain(forName: name) }
    let model = LibraryLocationModel(store: LibraryLocationStore { defaults }, isICloudAvailable: true)
    var chosen = [LibraryLocation]()
    model.chosen = { chosen.append($0) }
    #expect(!model.syncs)
    model.choose(.thisDevice)
    #expect(!model.syncs)
    model.choose(.synced)
    #expect(model.syncs)
    #expect(chosen == [.thisDevice, .synced])
    #expect(LibraryLocationModel(store: LibraryLocationStore { defaults }, isICloudAvailable: true).choice == .synced)
  }

  @Test("should never offer iCloud while XCTest hosts the app")
  func shouldNotOfferICloudUnderTests() {
    #expect(!LibraryLocationModel.live().isICloudAvailable)
  }
}

@Suite("Device services", TestTimeLimit.quick)
struct DeviceServicesTests {
  @Test("should keep one device id per device and name the device by its kind")
  func shouldKeepTheDeviceID() throws {
    let name = "com.shadow.apps.reader.tests.\(UUID().uuidString)"
    guard let defaults = UserDefaults(suiteName: name) else { throw LibraryFixtureError() }
    defer { defaults.removePersistentDomain(forName: name) }
    let first = ReaderDevice.id(in: defaults)
    #expect(ReaderDevice.id(in: defaults) == first)
    #expect(!ReaderDevice.kind.isEmpty)
  }

  @Test("should count an expensive or constrained network as metered")
  func shouldCountMeteredPaths() {
    #expect(!NetworkState(isOnline: true, isExpensive: false, isConstrained: false).conditions(isLowPower: false).isMetered)
    #expect(NetworkState(isOnline: true, isExpensive: true, isConstrained: false).conditions(isLowPower: false).isMetered)
    #expect(NetworkState(isOnline: true, isExpensive: false, isConstrained: true).conditions(isLowPower: false).isMetered)
    let offline = NetworkState(isOnline: false, isExpensive: false, isConstrained: false).conditions(isLowPower: true)
    #expect(!offline.isOnline)
    #expect(offline.isLowPower)
  }

  @Test("should read the free space of the volume holding a folder")
  func shouldReadFreeSpace() throws {
    let space = VolumeStorageSpace().availableBytes(at: FileManager.default.temporaryDirectory)
    #expect((space ?? 0) > 0)
  }
}

@Suite("ReaderVaultOpener", TestTimeLimit.standard)
@MainActor
struct ReaderVaultOpenerTests {
  @Test("should open both stores in the library's folder, with its work folder beside them")
  func shouldOpenOnDisk() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "reader-vault-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: root) }
    let vault = try ReaderVaultOpener.vault(in: root)
    let opened = try await ReaderVaultOpener.open(.vault(vault))
    defer {
      try? opened.stores.main.close()
      try? opened.stores.content.close()
    }
    #expect(opened.workDirectory == root.appending(path: "Default-Work", directoryHint: .isDirectory))
    #expect(FileManager.default.fileExists(atPath: opened.workDirectory.path(percentEncoded: false)))
    #expect(FileManager.default.fileExists(atPath: vault.databaseURL(.main).path(percentEncoded: false)))
  }

  @Test("should keep the library in a temporary folder while XCTest hosts the app")
  func shouldOpenAsideUnderTests() throws {
    #expect(try ReaderVaultOpener.ownerLocation() == .temporary)
  }

  @Test("should report an open failure by its code")
  func shouldMapOpenErrors() {
    #expect(ReaderVaultOpenError.openFailed("x").vaultOpenError == .openFailed("x"))
    #expect(ReaderVaultOpenError.locationUnavailable("y").vaultOpenError == .locationUnavailable("y"))
    #expect(ReaderVaultOpenError.openFailed("x").code == "reader_vault.open_failed")
  }
}

@Suite("ContentStorePresence", TestTimeLimit.standard)
@MainActor
struct ContentStorePresenceTests {
  @Test("should find a novel on this device once it is downloaded, in its chapters' order, and say when that changes")
  func shouldFollowDownloads() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let presence = ContentStorePresence(stores: harness.stores)
    let novel = try LibraryHarness.novel("glass-stair")
    #expect(try await presence.novelsOnDevice().isEmpty)
    #expect(try await presence.chapterIDs(for: novel) == nil)

    let changed = Mutex(0)
    let watcher = Task {
      for await _ in presence.changes() { changed.withLock { $0 += 1 } }
    }
    defer { watcher.cancel() }
    try await Task.sleep(for: .milliseconds(100))
    #expect(changed.withLock { $0 } == 0)

    try await harness.add(try LibraryHarness.package())
    #expect(try await presence.novelsOnDevice() == [novel])
    #expect(try await presence.chapterIDs(for: novel)?.map(\.text) == ["c1", "c2"])
    try await LibraryHarness.eventually { changed.withLock { $0 } > 0 }

    _ = try await ContentRemoval.removeDownload(of: novel, in: harness.stores)
    #expect(try await presence.novelsOnDevice().isEmpty)
  }
}

@Suite("LibrarySweeper", TestTimeLimit.standard)
@MainActor
struct LibrarySweeperTests {
  private actor Forgotten {
    private(set) var novels: [NovelID] = []

    func add(_ novel: NovelID) { novels.append(novel) }
  }

  private struct Library {
    let harness: CatalogHarness
    let source: UUID
    let forgotten = Forgotten()

    var stores: ReaderStores { harness.stores }
    var writes: LibraryWrites { harness.library.writes }

    func sweeper() -> LibrarySweeper {
      let forgotten = forgotten
      return LibrarySweeper(
        stores: stores, mirror: harness.mirror, updates: harness.engine(), credentials: harness.credentials, forgetNovel: { novel in Task { await forgotten.add(novel) } })
    }

    /// A novel downloaded from the catalog, whose work names the source.
    func download(_ id: String) async throws -> NovelID {
      let novel = SiteNovel(id: id, title: id)
      try harness.site.publish([novel])
      try await harness.engine().follow(try harness.site.entry(novel), from: source)
      try await harness.importDirectly(novel)
      return try LibraryHarness.novel(id)
    }

    func refreshMirror(of source: UUID) async throws {
      _ = try await harness.service().refresh(try await harness.summary(source))
    }

    func mirrors(_ novel: NovelID, from source: UUID) async throws -> Bool { try await harness.mirror.entry(novel, source: source) != nil }

    func onDevice() async throws -> Set<NovelID> { try await stores.content.read(ContentStorePresence.novels) }

    func sweep() async {
      var memory = LibrarySweeper.Memory()
      await sweeper().sweep(&memory)
    }
  }

  private static func library() async throws -> Library {
    let harness = try CatalogHarness()
    let source = try await harness.addSource()
    try harness.credentials.save(.bearer("secret"), for: source, at: try CatalogFixture.url())
    return Library(harness: harness, source: source)
  }

  @Test("should never delete a removed novel's download, whether it came from a catalog or a file")
  func shouldKeepRemovedDownloads() async throws {
    let library = try await Self.library()
    defer { library.harness.tearDown() }
    let catalogNovel = try await library.download("harbor-lights")
    try await library.harness.base.add(try LibraryHarness.package())
    let fileNovel = try LibraryHarness.novel("glass-stair")
    let running = Task { await library.sweeper().follow() }
    defer { running.cancel() }

    try await library.writes.removeFromLibrary(catalogNovel)
    try await library.writes.removeFromLibrary(fileNovel)
    try await Task.sleep(for: .milliseconds(200))

    #expect(try await library.onDevice() == [catalogNovel, fileNovel])
    #expect(await library.forgotten.novels.isEmpty)
  }

  @Test("should keep the download of a novel removed and then restored")
  func shouldKeepARestoredNovel() async throws {
    let library = try await Self.library()
    defer { library.harness.tearDown() }
    let novel = try await library.download("glass-stair")
    let running = Task { await library.sweeper().follow() }
    defer { running.cancel() }

    try await library.writes.removeFromLibrary(novel)
    try await library.writes.restoreToLibrary(novel)
    try await Task.sleep(for: .milliseconds(200))

    #expect(try await library.onDevice() == [novel])
  }

  @Test("should forget a removed novel's ledger, appearance and cover once nothing of it is on this device, once")
  func shouldForgetNovelsWithNothingHere() async throws {
    let library = try await Self.library()
    defer { library.harness.tearDown() }
    let novel = try await library.download("glass-stair")
    let running = Task { await library.sweeper().follow() }
    defer { running.cancel() }

    try await library.writes.removeFromLibrary(novel)
    try await Task.sleep(for: .milliseconds(100))
    #expect(await library.forgotten.novels.isEmpty)

    try await DownloadRemover(stores: library.stores, searchIndex: NoSearchIndex()).remove(novel)
    for _ in 0..<400 where await library.forgotten.novels.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
    _ = try await library.harness.addSource(named: "Another", at: "https://another.example.org/library/")
    try await Task.sleep(for: .milliseconds(100))
    #expect(await library.forgotten.novels == [novel])
  }

  @Test("should clear a source's token, mirror and ledger only once it is removed")
  func shouldForgetRemovedSources() async throws {
    let library = try await Self.library()
    defer { library.harness.tearDown() }
    let novel = try await library.download("glass-stair")
    try await library.refreshMirror(of: library.source)
    await library.sweep()
    #expect(library.harness.credentials.stored[library.source] == .bearer("secret"))
    #expect(try await library.mirrors(novel, from: library.source))

    try await library.writes.removeSource(library.source)
    await library.sweep()

    #expect(library.harness.credentials.stored[library.source] == nil)
    #expect(try await !library.mirrors(novel, from: library.source))
    #expect(try await library.onDevice() == [novel])
  }

  @Test("should keep the mirror of a source added after the sweep read the library")
  func shouldKeepASourceAddedMeanwhile() async throws {
    let library = try await Self.library()
    defer { library.harness.tearDown() }
    let novel = try await library.download("glass-stair")
    try await library.refreshMirror(of: library.source)
    var memory = LibrarySweeper.Memory(liveSources: [UUID()])

    await library.sweeper().act(on: LibrarySweeper.Snapshot(), onDevice: [], memory: &memory)

    #expect(try await library.mirrors(novel, from: library.source))
    #expect(library.harness.credentials.stored[library.source] == .bearer("secret"))
  }

  @Test("should read live and removed sources and removed novels from the library's records")
  func shouldSnapshotTheLibrary() async throws {
    let library = try await Self.library()
    defer { library.harness.tearDown() }
    let catalogNovel = try await library.download("harbor-lights")
    try await library.harness.base.add(try LibraryHarness.package())
    let fileNovel = try LibraryHarness.novel("glass-stair")
    #expect(try await library.stores.main.read(LibrarySweeper.snapshot) == LibrarySweeper.Snapshot(liveSources: [library.source]))

    try await library.writes.removeSource(library.source)
    try await library.writes.removeFromLibrary(catalogNovel)
    try await library.writes.removeFromLibrary(fileNovel)

    #expect(
      try await library.stores.main.read(LibrarySweeper.snapshot)
        == LibrarySweeper.Snapshot(removedSources: [library.source], removedNovels: [catalogNovel, fileNovel]))
  }
}

@Suite("PendingOpens", TestTimeLimit.quick)
@MainActor
struct PendingOpensTests {
  @Test("should keep a file received before any window can import it, hand it over once, and drop a duplicate still waiting")
  func shouldQueueOpensUntilTaken() {
    let opens = PendingOpens()
    let file = URL(filePath: "/tmp/the-glass-stair.shadownovel")
    let other = URL(filePath: "/tmp/harbor-lights.shadownovel")

    opens.receive(file)
    opens.receive(file)
    opens.receive(other)

    #expect(opens.received == 2)
    #expect(opens.take() == file)
    #expect(opens.take() == other)
    #expect(opens.take() == nil)
  }

  @Test("should ignore a link that is not a file")
  func shouldIgnoreLinks() throws {
    let opens = PendingOpens()
    opens.receive(try #require(URL(string: "https://catalog.example.org/")))
    #expect(opens.take() == nil)
    #expect(opens.received == 0)
  }
}

@Suite("ReaderServices", TestTimeLimit.standard)
@MainActor
struct ReaderServicesTests {
  @Test("should build one set of services per open library and replace it when another opens")
  func shouldCacheServicesPerLibrary() async throws {
    let first = try LibraryHarness()
    defer { first.tearDown() }
    let second = try LibraryHarness()
    defer { second.tearDown() }
    let libraries = [first, second].map { ReaderOpenedLibrary(stores: $0.stores, workDirectory: $0.root.appending(path: "Work", directoryHint: .isDirectory)) }
    var made = 0
    let cache = ReaderServicesCache { opened in
      made += 1
      return ReaderServices(opened: opened, seams: .inProcess, syncedBlob: nil, defaults: first.defaults, device: DeviceID(id: UUID(), name: "Test"))
    }
    defer { cache.close() }

    #expect(cache.services(for: libraries[0]) == nil)
    cache.open(libraries[0])
    let services = try #require(cache.services(for: libraries[0]))
    cache.open(libraries[0])
    #expect(cache.services(for: libraries[0]) === services)
    #expect(cache.services(for: libraries[1]) == nil)
    cache.open(libraries[1])
    #expect(cache.services(for: libraries[1]) !== services)
    #expect(cache.services(for: libraries[0]) == nil)
    #expect(made == 2)
  }

  @Test("should follow the app theme from the library's settings")
  func shouldFollowTheTheme() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let library = harness.library()
    let settings = LibrarySettingsStore(stores: harness.stores, writes: library.writes)
    let theme = AppThemeModel(settings: settings)
    let observer = Task { await theme.observe() }
    defer { observer.cancel() }
    #expect(theme.colorScheme == nil)
    try await library.writes.updateSettings { $0.appTheme = .known(.dark) }
    try await LibraryHarness.eventually { theme.colorScheme == .dark }
    try await library.writes.updateSettings { $0.appTheme = .unknown("sepia") }
    try await LibraryHarness.eventually { theme.colorScheme == nil }
  }
}

@Suite("ReaderUITestMode", TestTimeLimit.standard)
@MainActor
struct ReaderUITestModeTests {
  private static func options(_ arguments: [String]) throws(UITestLaunchError) -> UITestLaunchOptions {
    try UITestLaunchOptions(arguments: [UITestLaunchOptions.flag, UITestLaunchOptions.flagValue] + arguments)
  }

  private static func mode(_ arguments: [String] = [], demo: Bool = false) throws(UITestLaunchError) -> ReaderUITestMode {
    try ReaderUITestMode(options: try options(arguments), isDemoRequested: demo) { () throws(VaultOpenError) in nil }
  }

  @Test("should refuse the demo, a fixed clock, a named zone and a scenario Reader does not have")
  func shouldRefuseWhatReaderCannotRun() throws {
    #expect(throws: UITestLaunchError.self) { try Self.mode(demo: true) }
    #expect(throws: UITestLaunchError.self) { try Self.mode([ReaderUITestMode.scenarioFlag, "fresh"]) }
    #expect(throws: UITestLaunchError.self) { try Self.mode([ReaderUITestMode.timeZoneFlag, "Europe/Berlin"]) }
    #expect(try Self.mode().scenario == .empty)
    #expect(try Self.mode([ReaderUITestMode.scenarioFlag, "update-available"]).scenario == .updateAvailable)
  }

  @Test("should keep the library on this device in every scenario but the welcome")
  func shouldPresetTheLocation() {
    for scenario in ReaderUITestScenario.allCases {
      #expect(scenario.presetLocation == (scenario == .welcome ? nil : .thisDevice))
    }
  }

  @Test("should answer where the library lives before the location is first read, and never replace an answer already given")
  func shouldPresetBeforeTheFirstRead() throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let store = LibraryLocationStore { harness.defaults }

    ReaderUITestMode.preset(.library, in: store)
    #expect(LibraryLocationModel(store: store, isICloudAvailable: true).choice == .thisDevice)
    store.save(.synced)
    ReaderUITestMode.preset(.library, in: store)
    #expect(store.load() == .synced)
  }

  @Test("should leave the welcome unanswered")
  func shouldLeaveTheWelcomeUnanswered() throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let store = LibraryLocationStore { harness.defaults }

    ReaderUITestMode.preset(.welcome, in: store)

    #expect(store.load() == nil)
    #expect(LibraryLocationModel(store: store, isICloudAvailable: true).choice == nil)
  }

  @Test("should read any file opened under a UI test as the import scenario's novel")
  func shouldImportTheLaunchFile() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let model = NovelImportModel(importer: UITestNovelImporter(importer: ContentImporter(stores: harness.stores)))
    await model.open(url: UITestNovelImporter.launchURL)
    #expect(model.review?.preview.title == "The Lantern Keeper")
    #expect(await model.confirm()?.text == "the-lantern-keeper")
  }
}

extension ReaderSeams {
  /// Everything answered in the process: the UI-test catalog, tokens in memory, no notifications and no daily check.
  static var inProcess: ReaderSeams {
    ReaderSeams(
      transport: ReaderUITestCatalogSite.shared, downloads: ReaderUITestCatalogSite.shared, credentials: UITestCatalogCredentials(), conditions: FixedConditions(),
      notifier: NoUpdateNotifier(),
      space: nil, coverDisk: nil, schedulesUpdates: false, importer: { ReaderNovelImporter(stores: $0) })
  }
}
