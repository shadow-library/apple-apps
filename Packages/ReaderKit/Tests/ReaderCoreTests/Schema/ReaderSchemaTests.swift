import Foundation
import ShadowCore
import ShadowStore
import ShadowSync
import Testing

@testable import ReaderCore

@Suite("ReaderSchema", TestTimeLimit.quick)
struct ReaderSchemaTests {
  private typealias F = ReaderStoreFixture

  private static let frozen: [(store: ReaderStoreKind, path: String, version: Int)] = [
    (.main, "schema/registry-v1.json", 1), (.content, "schema/content-registry-v1.json", 1),
    (.content, "schema/content-registry-v2.json", 2), (.content, "schema/content-registry-v3.json", 3),
  ]

  @Test func shouldMatchTheFrozenRegistryDescriptions() throws {
    for (store, path, version) in Self.frozen where store.registry.version == version {
      #expect(
        store.registry.canonicalDescription() == (try F.fixture(path)),
        """
        The \(store.rawValue) registry no longer matches Fixtures/\(path). A synced kind's shape or a field's rule never changes once shipped, and a kind or \
        field is never removed. To add kinds or fields, raise the store's version (ReaderSchema.version or ReaderContentSchema.version), save the new \
        canonical description beside v1 and add it to this list.
        """)
    }
  }

  @Test func shouldStayCompatibleWithEveryFrozenRegistry() throws {
    for (store, path, version) in Self.frozen {
      let frozen = try SchemaRegistry(canonicalDescription: try F.fixture(path))
      #expect(frozen.version == version)
      #expect(store.registry.incompatibilities(with: frozen) == [], "the \(store.rawValue) registry cannot carry version \(version) additively")
    }
    #expect(Self.frozen.filter { $0.store == .main }.last?.version == ReaderSchema.version)
    #expect(Self.frozen.filter { $0.store == .content }.last?.version == ReaderContentSchema.version)
  }

  @Test func shouldKeepTheSyncFloorWithinTheMainRegistryVersions() {
    #expect((1...ReaderSchema.version).contains(ReaderSchema.syncFloor))
  }

  @Test func shouldReportADeliberatelyChangedRuleAsIncompatible() {
    let changed = ReaderSchema.entities.map { schema in
      guard schema.kind == ReaderKind.bookmark.entityKind, case .record(var fields) = schema.shape else { return schema }
      fields[BookmarkField.chapterID.rawValue] = .register
      return EntitySchema(kind: schema.kind, shape: .record(fields: fields), syncClass: schema.syncClass)
    }
    let problems = SyncKernelSchema.registry(version: ReaderSchema.version + 1, adding: changed).incompatibilities(with: ReaderSchema.registry)
    #expect(problems == ["field rd_bookmark.chapter_id changed rule from first writer wins to register"])
  }

  @Test func shouldDeclareEveryKindInExactlyTheStoreItNames() {
    for kind in ReaderKind.allCases {
      #expect(kind.rawValue.hasPrefix(ReaderCore.kindPrefix))
      #expect(!kind.rawValue.hasPrefix("_"))
      #expect(ReaderKind(kind.entityKind) == kind)
      let declaring = ReaderStoreKind.allCases.filter { $0.registry[kind.entityKind] != nil }
      #expect(declaring == [kind.store], "\(kind.rawValue) is declared in \(declaring)")
    }
    #expect(ReaderStoreKind.main.kinds == [.work, .progress, .status, .shelf, .bookmark, .source, .settings])
    #expect(ReaderStoreKind.content.kinds == [.book, .chapter, .image])
    #expect(Set(ReaderSchema.entities.map(\.kind)) == Set(ReaderStoreKind.main.kinds.map(\.entityKind)))
    #expect(Set(ReaderContentSchema.entities.map(\.kind)) == Set(ReaderStoreKind.content.kinds.map(\.entityKind)))
  }

  @Test func shouldSyncEveryKindAsGeneral() {
    for store in ReaderStoreKind.allCases { #expect(store.registry.schemas.allSatisfy { $0.syncClass == .general }) }
  }

  @Test func shouldCarryEverySyncKernelKindInBothRegistries() {
    for store in ReaderStoreKind.allCases {
      for schema in SyncKernelSchema.entities { #expect(store.registry[schema.kind] == schema, "\(schema.kind) is missing or changed in \(store.rawValue)") }
    }
  }

  @Test func shouldRefuseAKindTheStoreDoesNotDeclare() async throws {
    let stores = try ReaderStores.openInMemory()
    let chapter = try F.chapterRecord()
    let work = try F.work()
    await #expect(throws: StoreError.self) { try await stores.main.write { transaction in try chapter.create(in: &transaction) } }
    await #expect(throws: StoreError.self) { try await stores.content.write { transaction in try work.create(in: &transaction) } }
    #expect(try await stores.main.pendingChanges(limit: 10).isEmpty)
    #expect(try await stores.content.pendingChanges(limit: 10).isEmpty)
    _ = try await stores.store(for: .chapter).write { transaction in try chapter.create(in: &transaction) }
    _ = try await stores.store(for: .work).write { transaction in try work.create(in: &transaction) }
  }

  @Test func shouldRefuseAFieldOutsideAKind() async throws {
    let store = try ReaderStore.openInMemory(.main)
    let ref = ShelfRecord.ref(F.shelf)
    await #expect(throws: StoreError.self) { try await store.write { transaction in try transaction.set(ref, ["name": "Favourites", "token": "secret"]) } }
    #expect(try await store.read { transaction in try transaction.state(of: ref) } == nil)
  }

  @Test func shouldRefuseAKindOutsideTheList() async throws {
    let store = try ReaderStore.openInMemory(.main)
    let outside = try #require(EntityKind(ReaderCore.kindPrefix + "download"))
    #expect(ReaderKind(outside) == nil)
    let ref = EntityRef(kind: outside, key: EntityKey(uuid: UUID()))
    await #expect(throws: StoreError.self) { try await store.write { transaction in try transaction.set(ref, ["state": "done"]) } }
  }

  @Test func shouldRefuseToOpenAStoreANewerRegistryWrote() async throws {
    let root = try F.temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let vault = try ReaderVault(directory: root)
    let newer = SyncKernelSchema.registry(version: ReaderSchema.version + 1, adding: ReaderSchema.entities)
    let opened = try VaultStore.open(.file(vault.databaseURL(.main)), registry: newer, migrations: SyncEngine.migrations, admittedClasses: [.general])
    try opened.close()
    do {
      _ = try ReaderStore.open(.main, in: vault)
      Issue.record("a store a newer registry wrote was opened")
    } catch {
      guard case .registryDowngrade(let stored, let current) = error else { throw ReaderFixtureError(description: "unexpected \(error)") }
      #expect(stored == ReaderSchema.version + 1)
      #expect(current == ReaderSchema.version)
    }
  }

  @Test func shouldPinTheNaturalKeyHashes() throws {
    let novel = try F.novel()
    let keys: [(ReaderKey, String)] = [
      (.work(novel), "n:290d5437c47b95a83e44ef732add30f0e7f882fa"),
      (.progress(novel, device: F.device), "n:9099e3249cffb9928f742cfbf22a9ce573f85b64"),
      (.status(novel), "n:a64b6360dc512370d135eb8429c0f841c4b6dbdb"),
      (.settings, "n:34275f759a7296f08a80db85fd280355a775e9e1"),
      (.book(novel), "n:e2bcbddcd2beda5ed3ac33305562efa338b5922a"),
      (.chapter(novel, try F.chapter("c-9f2a")), "n:22cc79e6ff9b5c4ffc94f8047f5d964c06c2b4df"),
      (.image(novel, role: .known(.cover), sha256: try F.hash("b")), "n:8a19df943f9ba2d9495f7cd560e498f1b3694075"),
    ]
    for (key, pinned) in keys {
      #expect(key.ref.key.rawValue == pinned, "\(key.kind.rawValue) hashes its components differently; never reorder or rename them")
      #expect(try ReaderKey(stored: key.stored, of: key.ref) == key)
    }
  }

  @Test func shouldRefuseAStoredNaturalKeyThatDoesNotHashToItsRef() throws {
    let ref = ReaderKey.work(try F.novel()).ref
    #expect(throws: ReaderUnreadable.keyMismatch(ref)) { try ReaderKey(stored: ReaderKey.work(try F.novel("paper-moons")).stored, of: ref) }
    #expect(throws: ReaderUnreadable.invalid(field: "natural_key")) { try ReaderKey(stored: ["novel": "salt-and-static-3f1c", "extra": "x"], of: ref) }
    #expect(throws: ReaderUnreadable.invalid(field: "natural_key")) { try ReaderKey(stored: ["novel": ""], of: ref) }
    #expect(throws: ReaderUnreadable.invalid(field: "natural_key")) { try ReaderKey(stored: ["role": "cover"], of: ReaderKey.settings.ref) }
    #expect(throws: ReaderUnreadable.identity(ShelfRecord.ref(F.shelf))) { try ReaderKey(stored: [:], of: ShelfRecord.ref(F.shelf)) }
  }

  @Test func shouldHashOneNovelIdForEveryCaseOfItsUUID() throws {
    let lower = try F.novel("salt-and-static-0190f3a0-0000-7000-8000-0000000000a1")
    let upper = try F.novel("salt-and-static-0190F3A0-0000-7000-8000-0000000000A1")
    #expect(lower == upper)
    #expect(upper.text == "salt-and-static-0190f3a0-0000-7000-8000-0000000000a1")
    #expect(ReaderKey.work(lower).ref == ReaderKey.work(upper).ref)
    #expect(try F.novel("0190F3A0-0000-7000-8000-0000000000A1").text == "0190f3a0-0000-7000-8000-0000000000a1")
    #expect(try F.novel("Salt-and-Static").text == "Salt-and-Static", "a slug keeps its case")
    #expect(try F.novel("Salt-0190F3A0-0000-7000-8000-0000000000A1").text == "Salt-0190f3a0-0000-7000-8000-0000000000a1")
    #expect(NovelID(stored: .string("salt-and-static-0190F3A0-0000-7000-8000-0000000000A1")) == nil, "a stored id is already folded")
  }

  @Test func shouldHashOneNovelIdForEverySpellingOfTheSameText() throws {
    let composed = try F.novel("caf\u{E9}-1")
    let decomposed = try F.novel("cafe\u{301}-1")
    #expect(composed == decomposed)
    #expect(ReaderKey.work(composed).ref == ReaderKey.work(decomposed).ref)
    #expect(NovelID(stored: .string("cafe\u{301}-1")) == nil, "a stored id is already in its one spelling")
    for refused in ["", "a\u{0}b", "line\nbreak", String(repeating: "x", count: 257)] { #expect(NovelID(refused) == nil) }
  }
}
