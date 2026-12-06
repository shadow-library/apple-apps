import Foundation
import ShadowCore
import ShadowStore
import ShadowSync
import ShadowTestSupport
import Testing

@testable import ReaderCore

@Suite("ReaderStore", TestTimeLimit.standard)
struct ReaderStoreTests {
  private typealias F = ReaderStoreFixture

  @Test func shouldOpenBothStoresInSiblingDirectoriesOfTheLibrarysDirectory() throws {
    let root = try F.temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let libraries = root.appending(path: "Libraries", directoryHint: .isDirectory)
    let vault = try ReaderVault(directory: libraries)
    let stores = try ReaderStores.open(in: vault)
    for (store, path) in zip(ReaderStoreKind.allCases, ["Default/vault.sqlite", "Default-content/content.sqlite"]) {
      let url = vault.databaseURL(store)
      #expect(url.path(percentEncoded: false) == libraries.appending(path: path).path(percentEncoded: false))
      #expect(FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
      #expect(stores.store(store).blobDirectory?.deletingLastPathComponent().standardizedFileURL == url.deletingLastPathComponent().standardizedFileURL)
    }
    #expect(try FileManager.default.contentsOfDirectory(atPath: libraries.path(percentEncoded: false)).sorted() == ["Default", "Default-content"])
  }

  @Test func shouldReopenEachStoreAsTheSameReplicaWithItsOwnRegistry() throws {
    let root = try F.temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let vault = try ReaderVault(directory: root, name: "Personal")
    var replicas = Set<String>()
    for store in ReaderStoreKind.allCases {
      let first = try ReaderStore.open(store, in: vault)
      let second = try ReaderStore.open(store, in: vault)
      #expect(first.replica == second.replica)
      #expect(first.registry.canonicalDescription() == store.registry.canonicalDescription())
      replicas.insert(first.replica.description)
    }
    #expect(replicas.count == ReaderStoreKind.allCases.count)
  }

  @Test func shouldLeaveBothStoresInDeviceBackupsUntilAskedOtherwise() throws {
    let root = try F.temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let vault = try ReaderVault(directory: root)
    let stores = try ReaderStores.open(in: vault)
    for kind in ReaderStoreKind.allCases {
      #expect(!BackupExclusion.isExcluded(vault.databaseURL(kind).deletingLastPathComponent()), "\(kind.rawValue) starts excluded")
      try stores.store(kind).setExcludedFromBackup(true)
      try stores.store(kind).setExcludedFromBackup(false)
    }
  }

  @Test func shouldKeepEachStoresBlobsBesideItAndNameThemVerbatim() async throws {
    let root = try F.temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let stores = try ReaderStores.open(in: try ReaderVault(directory: root))
    let text = Data("# The Salt Road\n\nThe lamp flickered twice.".utf8)
    let blob = try await stores.blobs(.content).put(text)
    let base = try F.chapterRecord()
    let chapter = ChapterRecord(
      novel: base.novel, chapter: base.chapter, number: base.number, title: base.title, sha256: base.sha256, words: base.words, blob: blob, byteCount: text.count)
    _ = try await stores.content.write { transaction in try chapter.create(in: &transaction) }
    let stored = try await stores.content.read { transaction in try transaction.state(of: chapter.ref) }
    guard case .record(let record)? = stored else { throw ReaderFixtureError(description: "the chapter is not a record") }
    #expect(record.fields[ExactString("blob")]?.value == .string(blob.description))
    let local = try #require(try await stores.blobs(.content).localURL(of: blob))
    #expect(try Data(contentsOf: local) == text)
    #expect(local.path(percentEncoded: false).hasPrefix(try #require(stores.content.blobDirectory).path(percentEncoded: false)))
    #expect(try await stores.blobs(.main).localURL(of: blob) == nil, "the main store does not hold the content store's blobs")
  }

  @Test func shouldRefuseBlobsForAStoreHeldInMemory() throws {
    let stores = try ReaderStores.openInMemory()
    #expect(throws: BlobError.self) { try stores.blobs(.content) }
  }

  @Test func shouldRouteEveryKindToTheStoreThatDeclaresIt() throws {
    let stores = try ReaderStores.openInMemory()
    for kind in ReaderKind.allCases { #expect(stores.store(for: kind).registry[kind.entityKind] != nil) }
  }

  @Test func shouldRefuseLibraryNamesThatEscapeOrCollideWithAnotherLibrarysStores() throws {
    let root = URL(filePath: "/tmp/libraries", directoryHint: .isDirectory)
    for name in ["Default", "Personal 2", "work_log-b"] { #expect(try ReaderVault(directory: root, name: name).name == name) }
    for name in ["", ".", "..", ".hidden", " leading", "a/b", "Café", "Default-content", "Default-CONTENT", String(repeating: "a", count: 65)] {
      #expect(throws: ReaderVaultError.invalidName(name)) { try ReaderVault(directory: root, name: name) }
    }
  }

  @Test func shouldThrowAStoreErrorWhenAFileBlocksTheLibraryDirectory() throws {
    let root = try F.temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    try Data().write(to: root.appending(path: "Default-content"))
    #expect(throws: StoreError.self) { try ReaderStore.open(.content, in: try ReaderVault(directory: root)) }
  }
}
