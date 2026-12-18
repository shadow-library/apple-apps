import Foundation
import ShadowAI
import ShadowCore
import ShadowJobs
import ShadowStore
import ShadowSync
import Testing

@testable import AccrueCore

@Suite("AccrueSchema", TestTimeLimit.quick)
struct AccrueSchemaTests {
  private static let frozen: [(path: String, version: Int)] = [("schema/registry-v1.json", 1)]

  @Test func shouldMatchTheFrozenRegistryDescription() throws {
    let current = try #require(Self.frozen.last)
    #expect(current.version == AccrueSchema.version, "save the registry of version \(AccrueSchema.version) beside v1 and add it to this list")
    #expect(
      AccrueSchema.registry.canonicalDescription() == (try AccrueStoreFixture.fixture(current.path)),
      """
      The registry no longer matches Fixtures/\(current.path). A synced kind's shape, a field's rule or a retention limit never changes once shipped, and a kind \
      or field is never removed. To add kinds or fields, raise AccrueSchema.version, save the new canonical description beside v1 and add it to this list.
      """)
  }

  @Test func shouldStayCompatibleWithEveryFrozenRegistry() throws {
    for (path, version) in Self.frozen {
      let frozen = try SchemaRegistry(canonicalDescription: try AccrueStoreFixture.fixture(path))
      #expect(frozen.version == version)
      #expect(AccrueSchema.registry.incompatibilities(with: frozen) == [], "the registry cannot carry version \(version) additively")
    }
    #expect(AccrueSchema.syncFloor <= AccrueSchema.version)
  }

  @Test func shouldDeclareEveryKindInTheGeneralClass() {
    for kind in AccrueKind.allCases {
      #expect(kind.rawValue.hasPrefix("ac_"))
      #expect(AccrueSchema.registry[kind.entityKind]?.syncClass == .general)
      #expect(AccrueKind(kind.entityKind) == kind)
    }
    for kind in LedgerSchema.entities.map(\.kind) + JobSchema.entities.map(\.kind) { #expect(AccrueSchema.registry[kind] != nil, "\(kind.rawValue) is missing") }
  }

  @Test func shouldLeaveOnlyKeyedAndAppendedKindsWithoutARemoval() {
    let kept = AccrueKind.allCases.filter { !AccrueSchema.isRemovable($0) }
    #expect(Set(kept) == [.accountSettings, .expenseChange, .expenseCategory, .fxRate, .periodClose, .insightSchedule])
  }

  @Test func shouldRefuseAFieldOutsideAKind() async throws {
    let store = try AccrueStore.openInMemory()
    let ref = SubscriptionRecord.ref(AccrueStoreFixture.subscription)
    await #expect(throws: StoreError.self) {
      try await store.write { transaction in try transaction.set(ref, ["name": "Music", "colour": "red"]) }
    }
    #expect(try await store.read { transaction in try transaction.state(of: ref) } == nil)
  }

  @Test func shouldPinTheNaturalKeyHashes() throws {
    let date = try AccrueStoreFixture.date("2026-11-20")
    let keys: [(AccrueKey, String)] = [
      (.expenseCategory(try AccrueStoreFixture.category("groceries")), "n:dcf6028a259e223934bbc306a989b4fc04901cee"),
      (.fxRate(base: try AccrueStoreFixture.currency("JPY"), quote: try AccrueStoreFixture.currency("EUR"), date: date), "n:e113b84fb6437aff31c73183733b594929d25932"),
      (.accountSettings, "n:4e4e12064bb292a0432041b90fa4dc38147e7aa0"),
      (.insightSchedule, "n:3c9d05cf35b0d73cd0ee3d2e6a0e951fc4697d35"),
      (.periodClose(budget: AccrueStoreFixture.budget, periodStart: date), "n:36e26df4aabee9af2a9f8b5193d20efb59fa9dbd"),
    ]
    for (key, pinned) in keys {
      #expect(key.ref.key.rawValue == pinned, "\(key.kind.rawValue) hashes its components differently; never reorder or rename them")
      #expect(try AccrueKey(stored: key.stored, of: key.ref) == key)
    }
  }

  @Test func shouldRefuseAStoredNaturalKeyThatDoesNotHashToItsRef() throws {
    let date = try AccrueStoreFixture.date("2026-11-20")
    let close = AccrueKey.periodClose(budget: AccrueStoreFixture.budget, periodStart: date)
    let other = AccrueKey.periodClose(budget: AccrueStoreFixture.budget, periodStart: try AccrueStoreFixture.date("2026-11-21"))
    #expect(throws: AccrueUnreadable.keyMismatch(close.ref)) { try AccrueKey(stored: other.stored, of: close.ref) }
    #expect(throws: AccrueUnreadable.invalid(field: "natural_key")) { try AccrueKey(stored: ["period_start": "2026-11-20", "extra": "x"], of: close.ref) }
    #expect(throws: AccrueUnreadable.invalid(field: "natural_key")) { try AccrueKey(stored: ["extra": "x"], of: AccrueKey.accountSettings.ref) }
    let subscription = SubscriptionRecord.ref(AccrueStoreFixture.subscription)
    #expect(throws: AccrueUnreadable.identity(subscription)) { try AccrueKey(stored: [:], of: subscription) }
  }
}
