import Foundation
import ShadowStore

@testable import ReaderCore

struct ImportHarness {
  let root: URL
  let stores: ReaderStores

  var importer: ContentImporter { ContentImporter(stores: stores) }
  var reads: ContentReads { ContentReads(stores: stores) }

  static func withStores(_ body: (ImportHarness) async throws -> Void) async throws {
    let root = try ReaderStoreFixture.temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    try await body(ImportHarness(root: root, stores: try ReaderStores.open(in: try ReaderVault(directory: root))))
  }

  @discardableResult
  func add(_ fixture: NovelFixture, through importer: ContentImporter? = nil) async throws -> (preview: ImportPreview, outcome: ImportOutcome) {
    let package = try fixture.package()
    let importer = importer ?? self.importer
    let preview = try await importer.preview(package)
    return (preview, try await importer.apply(package, preview: preview))
  }

  func text(_ chapter: String, of fixture: NovelFixture = NovelFixture()) async throws -> String {
    try await reads.markdown(of: try ReaderStoreFixture.chapter(chapter), in: try ReaderStoreFixture.novel(fixture.id)).text
  }

  func work(_ fixture: NovelFixture = NovelFixture()) async throws -> ReaderEntry<WorkRecord>? {
    let novel = try ReaderStoreFixture.novel(fixture.id)
    return try await stores.main.read { transaction in try WorkRecord.read(key: .work(novel), in: transaction) }.entry
  }

  func book(_ fixture: NovelFixture = NovelFixture()) async throws -> ReaderEntry<BookRecord>? {
    let novel = try ReaderStoreFixture.novel(fixture.id)
    return try await stores.content.read { transaction in try BookRecord.read(key: .book(novel), in: transaction) }.entry
  }

  func pendingChanges(_ kind: ReaderStoreKind) async throws -> Int {
    try await stores.store(kind).pendingChanges(limit: Int.max).count
  }
}
