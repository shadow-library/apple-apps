import Foundation
import ShadowCore

public enum ReaderUITestSeedError: ShadowError {
  case library(LibraryError)
  case content(ContentWriteError)
  case index(SearchIndexError)
  case updates(UpdateError)
  case invalid(String)

  public var code: String {
    switch self {
    case .library(let error): error.code
    case .content(let error): error.code
    case .index(let error): error.code
    case .updates(let error): error.code
    case .invalid: "reader_uitest.invalid_content"
    }
  }

  public var errorDescription: String? {
    switch self {
    case .library(let error): error.errorDescription
    case .content(let error): error.errorDescription
    case .index(let error): error.errorDescription
    case .updates(let error): error.errorDescription
    case .invalid(let reason): reason
    }
  }
}

/// The fixed libraries UI tests launch into, written through the core's own writes at a fixed instant and with ids derived from the scenario's name, so
/// a seed holds the same records on every run. Catalogs are answered by `ReaderUITestCatalogSite`; nothing reads the network or a file.
public enum ReaderUITestScenario: String, CaseIterable, Sendable {
  /// An empty library kept on this device.
  case empty
  /// No answer yet to where the library lives.
  case welcome
  /// Two downloaded novels.
  case library
  /// An empty library with the sample catalog added.
  case catalog
  /// One novel downloaded from the sample catalog at its first revision, the catalog now serving a second with a new chapter.
  case updateAvailable = "update-available"
  /// An empty library that opens a novel file at launch, as Open With does, so its import review shows without the system picker.
  case importReview = "import-review"
  /// An empty library with two private catalogs whose addresses moved after their keys and token were saved on this device.
  case movedCatalogs = "moved-catalogs"
  /// One downloaded novel with tables, panels, footnotes, placed scenes and a gallery.
  case richContent = "rich-content"
  /// An empty library with a catalog whose one novel, listed with every detail, never finishes downloading.
  case heldDownload = "held-download"

  static let idDomain = "com.shadow.library.readercore.uitest"

  public static let seededAt = Date(timeIntervalSince1970: 1_781_510_400)

  /// Whether the launch has already answered where the library lives; only the welcome asks.
  public var answersLocation: Bool { self != .welcome }

  var sourceID: UUID { derivedID(Self.idDomain, "\(rawValue)\u{0}source") }

  public var savedCredentials: [UUID: BoundCatalogCredential] {
    guard self == .movedCatalogs else { return [:] }
    return Dictionary(
      uniqueKeysWithValues: ReaderUITestPrivateCatalogs.all.compactMap { catalog in
        SourceURL(catalog.formerAddress).map { (sourceID(of: catalog), BoundCatalogCredential(catalog.credential, to: $0)) }
      })
  }

  func sourceID(of catalog: ReaderUITestPrivateCatalog) -> UUID { derivedID(Self.idDomain, "\(rawValue)\u{0}source\u{0}\(catalog.name)") }
}

/// Writes a scenario into a fresh library. `downloads` is the update engine's folder for resumable downloads, which following a novel needs.
public struct ReaderUITestSeed: Sendable {
  let stores: ReaderStores
  let downloads: URL

  public init(stores: ReaderStores, downloads: URL) {
    self.stores = stores
    self.downloads = downloads
  }

  public func seed(_ scenario: ReaderUITestScenario) async throws(ReaderUITestSeedError) {
    let clock: LibraryClock = { ReaderUITestScenario.seededAt }
    switch scenario {
    case .empty, .welcome, .importReview: return
    case .library:
      try await add(try ReaderUITestNovels.glassStair.package(), clock: clock)
      try await add(try ReaderUITestNovels.harborLights.package(), clock: clock)
    case .richContent:
      try await add(try ReaderUITestRichNovel.package(), clock: clock)
    case .catalog:
      _ = try await addSampleCatalog(scenario, clock: clock)
    case .heldDownload:
      _ = try await addCatalog(scenario.sourceID, named: ReaderUITestCatalogSite.name, at: ReaderUITestCatalogSite.heldBase, clock: clock)
    case .movedCatalogs:
      for catalog in ReaderUITestPrivateCatalogs.all {
        _ = try await addCatalog(scenario.sourceID(of: catalog), named: catalog.name, at: catalog.address, clock: clock)
      }
    case .updateAvailable:
      let source = try await addSampleCatalog(scenario, clock: clock)
      let engine = UpdateEngine(
        stores: stores, mirror: CatalogMirror(store: stores.content), directory: downloads, transport: ReaderUITestCatalogSite.shared,
        downloads: ReaderUITestCatalogSite.shared, clock: clock)
      let entry = try ReaderUITestNovels.glassStair.entry()
      do throws(UpdateError) {
        try await engine.follow(entry, from: source)
      } catch {
        throw .updates(error)
      }
      try await add(try ReaderUITestNovels.glassStair.package(), clock: clock)
    }
  }

  private func addSampleCatalog(_ scenario: ReaderUITestScenario, clock: @escaping LibraryClock) async throws(ReaderUITestSeedError) -> UUID {
    try await addCatalog(scenario.sourceID, named: ReaderUITestCatalogSite.name, at: ReaderUITestCatalogSite.base, clock: clock)
  }

  private func addCatalog(_ id: UUID, named name: String, at address: String, clock: @escaping LibraryClock) async throws(ReaderUITestSeedError) -> UUID {
    guard let url = SourceURL(address) else { throw .invalid("the address of \(name) is not valid") }
    do throws(LibraryError) {
      return try await LibraryWrites(stores: stores, clock: clock, makeID: { id }).addSource(named: name, at: url)
    } catch {
      throw .library(error)
    }
  }

  private func add(_ package: ReadingPackage, clock: @escaping LibraryClock) async throws(ReaderUITestSeedError) {
    let importer = ContentImporter(stores: stores, clock: clock)
    let outcome: ImportOutcome
    do throws(ContentWriteError) {
      let preview = try await importer.preview(package)
      outcome = try await importer.apply(package, preview: preview)
    } catch {
      throw .content(error)
    }
    do throws(SearchIndexError) {
      _ = try await ChapterIndexer(index: ChapterTextIndex(stores: stores)).apply(outcome: outcome, reads: ContentReads(stores: stores))
    } catch {
      throw .index(error)
    }
  }
}
