import Foundation
import GRDB
import ShadowCore
import ShadowTestSupport
import Synchronization
import Testing

@testable import ShadowStore

private let note = EntityRef(kind: Fixture.note, key: Fixture.key("k1"))
private let draft = EntityRef(kind: Fixture.draft, key: Fixture.key("d1"))

/// Hands on what each remote apply deleted.
private final class PurgeRecorder: StoreReconciler {
  private let calls = Mutex<[[EntityRef: RemotePurge]]>([])

  var purges: [[EntityRef: RemotePurge]] { calls.withLock { $0 } }

  func reconcile(_ touched: [EntityRef], origin: ChangeOrigin, in database: Database) {}
  func reconcile(_ touched: [EntityRef], purges: [EntityRef: RemotePurge], in database: Database) { calls.withLock { $0.append(purges) } }
  func reset(in database: Database) {}
}

@Suite("Purges that say what was seen", TestTimeLimit.standard)
struct StorePurgeSightTests {
  private static func open() throws -> (store: VaultStore, recorder: PurgeRecorder) {
    let recorder = PurgeRecorder()
    return (try VaultStore.open(.inMemory, registry: Fixture.v1, wallClock: ManualClock().function, reconciler: recorder), recorder)
  }

  private static func set(_ fields: [String: JSONValue], _ clock: HLCTimestamp, _ ref: EntityRef = note) -> Data {
    Fixture.change(.set, ref.kind, ref.key, clock: clock, fields: fields).canonicalBytes()
  }

  private static func purge(_ clock: HLCTimestamp, seen: [HLCTimestamp]?) -> Data {
    Fixture.change(.purge, note.kind, note.key, clock: clock, fields: seen.map { PurgeSight($0).fields } ?? [:]).canonicalBytes()
  }

  @Test("should be written only when asked for")
  func shouldStateTheSightOnRequest() async throws {
    let (store, _) = try Self.open()
    _ = try await store.applyRemote([Self.set(["title": "a"], Fixture.clock(1, replica: 1)), Self.set(["status": "draft"], Fixture.clock(3, replica: 1))])
    let records = try await store.write { transaction in
      _ = try transaction.set(draft, ["title": "b"])
      return [try transaction.purge(draft), try transaction.purge(note, statingSeen: true)]
    }
    #expect(records[0].fields.isEmpty)
    #expect(records[1].fields == ["seen": [.string(Fixture.clock(3, replica: 1).description)]])
    #expect(try await store.loadState(.vault).state(of: note)?.isPurged == true)
  }

  @Test("should tell what the purging device had not seen, for each field by who wrote it")
  func shouldTellWhatWasUnseen() async throws {
    let (store, recorder) = try Self.open()
    let (seen, newer, other) = (Fixture.clock(1, replica: 1), Fixture.clock(5, replica: 1), Fixture.clock(2, replica: 2))
    _ = try await store.applyRemote([Self.set(["title": "a"], seen), Self.set(["status": "draft"], newer), Self.set(["body": "b"], other)])
    _ = try await store.applyRemote([Self.purge(Fixture.clock(9), seen: [seen])])
    let purge = try #require(recorder.purges.last?[note])
    #expect(purge.unseen == Set(purge.before.clocks.filter { $0 != seen }))
    #expect(purge.unseen.contains(newer) && purge.isWhole)
  }

  @Test("should take the state as it was right before, with what the same batch brought first")
  func shouldTakeTheStateBeforeThePurge() async throws {
    let (store, recorder) = try Self.open()
    let clock = Fixture.clock(1, replica: 1)
    let late = Self.set(["title": "late"], Fixture.clock(3, replica: 2))
    _ = try await store.applyRemote([Self.set(["title": "a"], clock), Self.purge(Fixture.clock(2, replica: 1), seen: [clock]), late])
    #expect(recorder.purges.count == 1)
    let purge = try #require(recorder.purges.first?[note])
    guard case .record(let state) = purge.before else { return #expect(Bool(false), "\(purge.before)") }
    #expect(state[field: "title"]?.value == "a")
    #expect(purge.unseen.isEmpty)
    _ = try await store.applyRemote([Self.purge(Fixture.clock(4, replica: 2), seen: [])])
    #expect(recorder.purges.flatMap(\.keys) == [note], "what is gone cannot be deleted again")
  }

  @Test("should say when the purging device had seen what never came here, and nothing of a purge that says nothing")
  func shouldTellWhatIsMissing() async throws {
    let (store, recorder) = try Self.open()
    let (here, missing) = (Fixture.clock(1, replica: 1), Fixture.clock(4, replica: 2))
    _ = try await store.applyRemote([Self.set(["title": "a"], here), Self.set(["title": "a"], here, draft)])
    _ = try await store.applyRemote([Self.purge(Fixture.clock(9), seen: [here, missing])])
    #expect(recorder.purges.last?[note]?.isWhole == false)
    #expect(recorder.purges.last?[note]?.unseen.isEmpty == true)
    _ = try await store.applyRemote([Fixture.change(.purge, draft.kind, draft.key, clock: Fixture.clock(9)).canonicalBytes()])
    #expect(recorder.purges.last?.isEmpty == true)
  }

  @Test("should be told by a base as it was by the change")
  func shouldOutliveTheChange() async throws {
    let (deleting, _) = try Self.open()
    let (store, recorder) = try Self.open()
    let (seen, unseen) = (Self.set(["title": "a"], Fixture.clock(1, replica: 1)), Fixture.clock(2, replica: 2))
    _ = try await deleting.applyRemote([seen])
    _ = try await deleting.write { transaction in try transaction.purge(note, statingSeen: true) }
    _ = try await store.applyRemote([seen, Self.set(["status": "draft"], unseen)])
    _ = try await store.applyRemote(try await deleting.ownSnapshot().lines)
    #expect(recorder.purges.last?[note]?.unseen == [unseen])
    let state = try await store.loadState(.vault)
    #expect(try VaultState(decodingLines: state.encodedLines()) == state)
  }

  /// What the build before this one left: its purges say nothing, and it has no place for what they could say.
  @Test("should go on in a store of an earlier build, with the digest it had there")
  func shouldGoOnInAnEarlierStore() async throws {
    let directory = TemporaryDirectory()
    let clock = Fixture.clock(1, replica: 1)
    let old = Fixture.change(.purge, draft.kind, draft.key, clock: Fixture.clock(2, replica: 1)).canonicalBytes()
    let digest = try await {
      let store = try VaultStore.open(.file(directory.storeURL), registry: Fixture.v1, wallClock: ManualClock().function)
      _ = try await store.applyRemote([Self.set(["title": "a"], clock), Self.set(["title": "b"], clock, draft), old])
      try await store.write { transaction in
        try transaction.database.execute(sql: "ALTER TABLE tombstone DROP COLUMN seen")
        try transaction.database.execute(sql: "DELETE FROM grdb_migrations WHERE identifier = ?", arguments: [KernelSchema.sightMigrationIdentifier])
      }
      return Fixture.state([Self.set(["title": "a"], clock), Self.set(["title": "b"], clock, draft), old].compactMap { try? Stored.record($0) }).digest
    }()
    let recorder = PurgeRecorder()
    let store = try VaultStore.open(.file(directory.storeURL), registry: Fixture.v1, wallClock: ManualClock().function, reconciler: recorder)
    #expect(try await store.loadState(.vault).digest == digest)
    let newer = Fixture.clock(3, replica: 2)
    _ = try await store.applyRemote([Self.set(["status": "draft"], newer), Self.purge(Fixture.clock(9), seen: [clock]), old])
    #expect(recorder.purges.last?[note]?.unseen == [newer])
    #expect(try await store.loadState(.vault).state(of: draft) == .purged(PurgedState(clock: Fixture.clock(2, replica: 1))))
  }

  @Test("should be what either of two purging devices had seen, in any order")
  func shouldJoinSights() throws {
    let (first, second) = (Fixture.clock(1, replica: 1), Fixture.clock(2, replica: 2))
    let purges = [[first], [second], nil].enumerated().map { offset, seen in
      Fixture.change(.purge, note.kind, note.key, clock: Fixture.clock(Int64(3 + offset)), fields: seen.map { PurgeSight($0).fields } ?? [:])
    }
    for order in [purges, purges.reversed()] {
      #expect(Fixture.state(order).state(of: note) == .purged(PurgedState(clock: Fixture.clock(3), sight: PurgeSight([first, second]))))
    }
  }

  @Test("should be no part of what a purge means: the entity is gone and later writes stay out")
  func shouldPurgeLikeAnyOther() throws {
    let clock = Fixture.clock(1, replica: 1)
    let set = Fixture.change(.set, note.kind, note.key, clock: clock, fields: ["title": "a"])
    let late = Fixture.change(.set, note.kind, note.key, clock: Fixture.clock(8, replica: 2), fields: ["title": "b"])
    let stated = Fixture.change(.purge, note.kind, note.key, clock: Fixture.clock(2), fields: PurgeSight([clock]).fields)
    let plain = Fixture.change(.purge, note.kind, note.key, clock: Fixture.clock(2))
    for order in [[set, stated, late], [stated, late, set]] {
      #expect(Fixture.state(order).state(of: note)?.isPurged == true)
      #expect(Fixture.state(order).refs == Fixture.state([set, plain, late]).refs)
      #expect(Fixture.state(order).foreign.isEmpty)
    }
  }

  @Test("should keep a purge whose members mean something else for the build that knows them")
  func shouldLeaveOtherMembersToANewerBuild() throws {
    let clock = JSONValue.string(Fixture.clock(1).description)
    for fields: [String: JSONValue] in [["seen": "all"], ["seen": [1]], ["seen": [clock, clock]], ["seen": [clock], "reason": "spam"], ["reason": "spam"]] {
      let purge = Fixture.change(.purge, note.kind, note.key, clock: Fixture.clock(2), fields: fields)
      #expect(Fixture.v1.foreignPart(of: purge) == purge, "\(fields)")
      #expect(!purge.absorbsForeign)
    }
  }
}
