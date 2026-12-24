import Foundation
import ShadowCore
import Testing

@testable import ShadowStore

private let note = EntityRef(kind: Fixture.note, key: Fixture.key("k1"))
private let draft = EntityRef(kind: Fixture.draft, key: Fixture.key("d1"))

@Suite("VaultStore stamped writes", TestTimeLimit.standard)
struct StoreStampTests {
  private static let stamp = WriteStamp(date: ManualClock.start.addingTimeInterval(-86_400), replica: ReplicaID(derivedID("com.shadow.library.shadowstore.tests", "stamp")))

  @Test("should lose to what another device wrote since, whichever arrives first")
  func shouldLoseToALaterEdit() async throws {
    let clock = ManualClock()
    let edited = try StoreFixture.open(clock: clock)
    _ = try await edited.write { transaction in try transaction.set(note, ["title": "edited"]) }
    clock.advance(by: 3_600)
    let late = try StoreFixture.open(clock: clock)
    _ = try await late.write { transaction in try transaction.stamped(as: Self.stamp) { try $0.set(note, ["title": "as made", "status": "draft"]) } }

    let (first, second) = (try await edited.allPending.map(\.line), try await late.allPending.map(\.line))
    _ = try await edited.applyRemote(second)
    _ = try await late.applyRemote(first)

    for store in [edited, late] { #expect(try await Self.title(in: store) == "edited") }
    #expect(try await edited.loadState(.vault) == late.loadState(.vault))
  }

  @Test("should give the same records the same clocks on every device")
  func shouldStampAlikeEverywhere() async throws {
    let stores = try [ManualClock(), ManualClock(ManualClock.start.addingTimeInterval(500))].map { try StoreFixture.open(clock: $0) }
    for store in stores {
      try await store.write { transaction in
        try transaction.stamped(as: Self.stamp) { transaction in
          _ = try transaction.set(note, ["title": "one"])
          _ = try transaction.revise(draft, body: ["text": "two"])
        }
      }
    }
    #expect(try await stores[0].loadState(.vault) == stores[1].loadState(.vault))
  }

  @Test("should put later writes of the device above the stamp, even with a clock that runs behind it")
  func shouldWriteAboveTheStamp() async throws {
    let store = try StoreFixture.open(clock: ManualClock(Self.stamp.date.addingTimeInterval(-86_400)))
    try await store.write { transaction in
      _ = try transaction.stamped(as: Self.stamp) { try $0.set(note, ["title": "as made"]) }
      _ = try transaction.set(note, ["title": "edited"])
    }
    #expect(try await Self.title(in: store) == "edited")
  }

  @Test("should keep the stamp through a rebuild, and out of what the clock check weighs")
  func shouldKeepTheStamp() async throws {
    let store = try StoreFixture.open()
    try await store.write { transaction in
      _ = try transaction.stamped(as: Self.stamp) { try $0.set(note, ["title": "as made"]) }
      _ = try transaction.set(draft, ["title": "written here"])
    }
    let stamped = try await store.allPending[0].line
    #expect(try await store.pendingClocks().count == 1)

    try await store.remint(to: ReplicaID(UUID.v7()), mode: .rebuild)

    #expect(try await store.allPending[0].line == stamped)
    #expect(try await Self.title(in: store) == "as made")
  }

  @Test("should stamp only what is written inside, and go back to the device's clock when that fails")
  func shouldEndTheStamp() async throws {
    let store = try StoreFixture.open()
    let clocks = try await store.write { transaction in
      #expect(throws: StoreError.self) { try transaction.stamped(as: Self.stamp) { try $0.set(note, [:]) } }
      return [try transaction.stamped(as: Self.stamp) { try $0.set(note, ["title": "a"]).clock }, try transaction.set(note, ["title": "b"]).clock]
    }
    #expect(clocks.map(\.replica) == [Self.stamp.replica, store.replica])
    #expect(clocks[0].date == Self.stamp.date && clocks[1].date == ManualClock.start)
  }

  @Test("should import with the stamp's clocks, so that a store that joins others changes nothing they wrote since")
  func shouldImportWithAStamp() async throws {
    let clock = ManualClock()
    let edited = try StoreFixture.open(clock: clock)
    _ = try await edited.write { transaction in try transaction.set(note, ["title": "edited"]) }
    clock.advance(by: 3_600)
    let restored = try StoreFixture.open(clock: clock)
    let entities: [ImportedEntity] = [.record(note, fields: ["title": "old", "status": "draft"])]
    let changes = try await VaultStore.importEntities([StoreImport(store: restored, entities: entities, kinds: [Fixture.note], stamp: Self.stamp)])

    _ = try await edited.applyRemote(try await restored.allPending.map(\.line))

    #expect(changes[0].map(\.clock.date) == [Self.stamp.date])
    #expect(try await Self.title(in: edited) == "edited")
  }

  private static func title(in store: VaultStore) async throws -> JSONValue? {
    guard case .record(let state)? = try await store.read({ transaction in try transaction.state(of: note) }) else { return nil }
    return state[field: "title"]?.value
  }
}
