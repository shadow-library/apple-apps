#if DEBUG
  import Foundation
  import ReaderCore
  import ShadowAppShell
  import ShadowCore
  import ShadowStore
  import Synchronization

  extension ReaderUITestScenario {
    var presetLocation: LibraryLocation? { answersLocation ? .thisDevice : nil }
  }

  /// Debug builds only: a UI-test launch (`UITestMode`) mapped onto Reader's seams. The library opens in the run's directory or, for a memory vault, in
  /// the app's temporary folder (the content store keeps its blobs only on disk), never the owner's, and is seeded with ReaderCore's scenario; catalogs
  /// are answered in the process by `ReaderUITestCatalogSite`, catalog credentials stay in memory, nothing is notified and no daily check runs. Reader has no demo,
  /// so `-ShadowDemo` stops the launch, as do a fixed clock and a named zone, which nothing in Reader reads.
  nonisolated struct ReaderUITestMode: Sendable {
    static let current: ReaderUITestMode? = launched(UITestMode.current)

    static let scenarioFlag = UITestLaunchOptions.flag + "Scenario"
    static let nowFlag = UITestLaunchOptions.flag + "Now"
    static let timeZoneFlag = UITestLaunchOptions.flag + "TimeZone"
    static let markerName = ".reader-scenario"

    let options: UITestLaunchOptions
    let scenario: ReaderUITestScenario
    let vaultDirectory: @Sendable () throws(VaultOpenError) -> URL?

    init(options: UITestLaunchOptions, isDemoRequested: Bool, vaultDirectory: @escaping @Sendable () throws(VaultOpenError) -> URL?) throws(UITestLaunchError) {
      if isDemoRequested { throw .invalidValue(flag: DemoDirectory.launchArgument, value: UITestLaunchOptions.flagValue) }
      if case .fixed(let now, _) = options.clock { throw .invalidValue(flag: Self.nowFlag, value: now.formatted(.iso8601)) }
      if let timeZone = options.timeZone { throw .invalidValue(flag: Self.timeZoneFlag, value: timeZone.identifier) }
      scenario = try options.scenario.map { name throws(UITestLaunchError) in try Self.scenario(named: name) } ?? .empty
      self.options = options
      self.vaultDirectory = vaultDirectory
    }

    static func scenario(named name: String) throws(UITestLaunchError) -> ReaderUITestScenario {
      guard let scenario = ReaderUITestScenario(rawValue: name) else { throw .invalidValue(flag: scenarioFlag, value: name) }
      return scenario
    }

    static func launched(_ mode: UITestMode?) -> ReaderUITestMode? {
      guard let mode else { return nil }
      do {
        return try ReaderUITestMode(options: mode.options, isDemoRequested: DemoDirectory.isRequested()) { () throws(VaultOpenError) in
          try mode.vaultDirectory(for: .reader)
        }
      } catch {
        fatalError("UI-test launch refused (\(error.code)): \(error.errorDescription ?? "")")
      }
    }

    /// Runs in `App.init`, before the delegate reads where the library lives: a scenario other than the welcome has already answered.
    @MainActor
    static func validateScenario() {
      guard let current else { return }
      preset(current.scenario, in: LibraryLocationStore { AppDefaults.suite(for: .reader) })
    }

    /// A relaunch keeps what the flow chose.
    @MainActor
    static func preset(_ scenario: ReaderUITestScenario, in store: LibraryLocationStore) {
      guard let location = scenario.presetLocation, store.load() == nil else { return }
      store.save(location)
    }

    @MainActor
    var seams: ReaderSeams {
      let site = ReaderUITestCatalogSite.shared
      return ReaderSeams(
        transport: site, downloads: site, credentials: UITestCatalogCredentials(scenario.savedCredentials), conditions: FixedDeviceConditions(conditions: DeviceConditions()),
        notifier: NoUpdateNotifier(), space: nil, coverDisk: nil, schedulesUpdates: false, importer: { UITestNovelImporter(importer: ContentImporter(stores: $0)) })
    }

    func open(wallClock: @escaping @Sendable () -> Date) async throws(ReaderVaultOpenError) -> ReaderOpenedLibrary {
      let directory: URL?
      do {
        directory = try vaultDirectory()
      } catch {
        throw .locationUnavailable(error.errorDescription ?? error.code)
      }
      let location = try directory.map { url throws(ReaderVaultOpenError) in ReaderVaultLocation.vault(try ReaderVaultOpener.vault(in: url)) } ?? .temporary
      let opened = try await ReaderVaultOpener.open(location, wallClock: wallClock)
      try await seed(opened, marker: directory?.appending(path: Self.markerName, directoryHint: .notDirectory))
      return opened
    }

    @MainActor
    func openLaunchImport(in importer: NovelImportModel) async {
      guard scenario == .importReview else { return }
      await importer.open(url: UITestNovelImporter.launchURL)
    }

    /// A disk vault records its scenario beside it, so a relaunch keeps what the flow did, and a launch naming another scenario for the same vault stops
    /// rather than mixing the two.
    private func seed(_ opened: ReaderOpenedLibrary, marker: URL?) async throws(ReaderVaultOpenError) {
      if let marker, let recorded = try Self.recorded(at: marker) {
        guard recorded == scenario.rawValue else {
          throw .openFailed("This run's library holds the scenario \(recorded), so it cannot open as \(scenario.rawValue); give each scenario its own vault key.")
        }
        return
      }
      do throws(ReaderUITestSeedError) {
        try await ReaderUITestSeed(stores: opened.stores, downloads: ReaderServices.downloadsDirectory(in: opened)).seed(scenario)
      } catch {
        throw .openFailed("The \(scenario.rawValue) scenario could not be seeded (\(error.code)).")
      }
      guard let marker else { return }
      do {
        try Data(scenario.rawValue.utf8).write(to: marker, options: .atomic)
      } catch {
        throw .locationUnavailable(error.localizedDescription)
      }
    }

    private static func recorded(at marker: URL) throws(ReaderVaultOpenError) -> String? {
      guard FileManager.default.fileExists(atPath: marker.path(percentEncoded: false)) else { return nil }
      do {
        return try String(contentsOf: marker, encoding: .utf8)
      } catch {
        throw .locationUnavailable(error.localizedDescription)
      }
    }
  }

  /// Any URL opened under a UI test reads as the scenario's novel file.
  nonisolated struct UITestNovelImporter: NovelImporting {
    static let launchURL = URL(filePath: "/uitest/the-lantern-keeper.shadownovel")

    let importer: ContentImporter

    func read(_ url: URL) async throws -> ReadingPackage { try ReaderUITestNovels.lanternKeeper.package() }

    func preview(_ package: ReadingPackage) async throws(ContentWriteError) -> ImportPreview { try await importer.preview(package) }

    func apply(_ package: ReadingPackage, preview: ImportPreview) async throws(ContentWriteError) -> ImportOutcome {
      try await importer.apply(package, preview: preview)
    }
  }

  /// Catalog credentials under a UI test live only in the process, as the shell keeps every other keychain store then.
  nonisolated final class UITestCatalogCredentials: CatalogCredentialStore, CustomStringConvertible {
    private let credentials: Mutex<[UUID: BoundCatalogCredential]>

    init(_ saved: [UUID: BoundCatalogCredential] = [:]) {
      credentials = Mutex(saved)
    }

    func credential(for source: UUID, at address: SourceURL) throws(CatalogError) -> CatalogCredential? { try peek(for: source, at: address) }

    func peek(for source: UUID, at address: SourceURL) throws(CatalogError) -> CatalogCredential? {
      try credentials.withLock { $0[source] }?.credential(for: address)
    }

    func save(_ credential: CatalogCredential, for source: UUID, at address: SourceURL) throws(CatalogError) {
      credentials.withLock { $0[source] = BoundCatalogCredential(credential, to: address) }
    }

    func remove(for source: UUID) throws(CatalogError) { _ = credentials.withLock { $0.removeValue(forKey: source) } }

    var description: String { "UITestCatalogCredentials(redacted)" }
  }
#endif
