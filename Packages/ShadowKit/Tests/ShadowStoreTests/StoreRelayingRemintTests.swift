import Foundation
import GRDB
import ShadowCore
import ShadowTestSupport
import Testing

@testable import ShadowStore

private struct AlsoFailure: Error {}

private func newReplica() -> ReplicaID {
  ReplicaID(UUID.v7())
}

@Suite("VaultStore re-mint relaying the vault")
struct StoreRelayingRemintTests {
  /// A store that wrote, applied others' changes and lines without a clock, and dropped some of what it sent.
  private static func store(_ generator: inout SeededGenerator) async throws -> VaultStore {
    let store = try VaultStore.open(.inMemory, registry: Fixture.v2)
    var factory = ChangeFactory()
    var known = [EntityRef: [String]]()
    var written = 0
    for _ in 0..<generator.int(in: 1...4) {
      let result = try await runLocal((0..<generator.int(in: 1...8)).map { _ in LocalOperation.random(&generator) }, in: store, known: known)
      known = result.known
      written += result.records.count
      _ = try await store.applyRemote(Remote.lines(factory.changes(&generator, count: 0...8), opaque: generator.chance(0.3) ? [generator.opaqueLine()] : [], &generator))
    }
    try await store.dropChanges(through: Int64(generator.int(in: 0...written)))
    return store
  }

  @Test("should log every vault change once, in clock order ahead of the pending ones, and leave the merged state as it was")
  func shouldRelayTheVault() async throws {
    try await forAll(iterations: 120) { generator in
      let store = try await Self.store(&generator)
      let before = try await store.loadState(.vault)
      let pending = try await store.allPending.map(\.line)

      try await store.remintRelayingVault(to: newReplica(), forgetting: { _ in false }, admitting: { _ in true })

      let log = try await store.allPending
      try #require(log.map(\.sequence) == (0..<log.count).map { Int64($0) + 1 })
      try #require(log.suffix(pending.count).map(\.line) == pending)
      try #require(Set(log.map(\.line)).count == log.count)
      let clocks = try log.map { try Stored.record($0.line).clock }
      let relayed = Array(clocks.dropLast(pending.count))
      try #require(relayed == relayed.sorted() && Set(relayed).isDisjoint(with: clocks.suffix(pending.count)))
      try #require(try await store.loadState(.vault) == before)
      try #require(try await store.loadState(.own) == before)
      let next = try await store.write { transaction in try transaction.set(EntityRef(kind: Fixture.note, key: Fixture.key("fresh")), ["title": "next"]) }
      try #require(clocks.allSatisfy { $0 < next.clock })
    }
  }

  @Test("should log a relayed change unchanged through a further re-mint")
  func shouldKeepRelayedChanges() async throws {
    var generator = SeededGenerator(seed: 7)
    let store = try await Self.store(&generator)
    try await store.remintRelayingVault(to: newReplica(), forgetting: { _ in false }, admitting: { _ in true })
    let log = try await store.allPending

    try await store.remint(to: newReplica(), mode: .keepState)

    #expect(try await store.allPending == log)
  }

  @Test("should remove what is forgotten from both states and the log, and tell the reconciler")
  func shouldForget() async throws {
    let reconciler = RecordingReconciler()
    let store = try VaultStore.open(.inMemory, registry: Fixture.v1, reconciler: reconciler)
    let kept = EntityRef(kind: Fixture.note, key: Fixture.key("k1"))
    let sent = EntityRef(kind: Fixture.note, key: Fixture.key("k2"))
    let unsent = EntityRef(kind: Fixture.draft, key: Fixture.key("d1"))
    try await store.write { transaction in _ = try transaction.set(sent, ["title": "sent"]) }
    try await store.dropChanges(through: 1)
    try await store.write { transaction in
      _ = try transaction.set(kept, ["title": "kept"])
      _ = try transaction.revise(unsent, body: "unsent")
    }
    let calls = reconciler.calls.count

    try await store.remintRelayingVault(to: newReplica(), forgetting: { $0 != kept }, admitting: { _ in true })

    for scope in StateScope.allCases { #expect(try await store.loadState(scope).refs == [kept]) }
    #expect(try await store.allPending.map { try Stored.record($0.line).ref } == [kept])
    let added = Array(reconciler.calls.dropFirst(calls))
    #expect(added.count == 1 && added.first?.origin == .remote && added.first?.touched == [sent, unsent].sorted())
  }

  @Test("should keep here a class that is not admitted, and lines without a clock out of the own writes where kinds it does not know are not admitted")
  func shouldLeaveOutWhatIsNotAdmitted() async throws {
    let store = try VaultStore.open(.inMemory, registry: Fixture.v1)
    var generator = SeededGenerator(seed: 1)
    let unknown = Fixture.change(.set, Fixture.tag, Fixture.key("t1"), clock: Fixture.clock(1), fields: ["label": "x"])
    let known = Fixture.change(.set, Fixture.note, Fixture.key("k1"), clock: Fixture.clock(2), fields: ["title": "x"])
    let opaque = generator.opaqueLine()
    _ = try await store.applyRemote([unknown.canonicalBytes(), known.canonicalBytes(), opaque])

    try await store.remintRelayingVault(to: newReplica(), forgetting: { _ in false }, admitting: { $0 == Fixture.v1[Fixture.note]?.syncClass })

    #expect(try await store.allPending.map { try Stored.record($0.line).entity } == [Fixture.note])
    let (own, vault) = (try await store.loadState(.own), try await store.loadState(.vault))
    #expect(own.opaqueLines.isEmpty && own.foreign.isEmpty)
    #expect(vault.opaqueLines.count == 1 && vault.foreign.count == 1)
  }

  @Test("should leave everything as it was when the extra work throws")
  func shouldRollBack() async throws {
    var generator = SeededGenerator(seed: 3)
    let store = try await Self.store(&generator)
    let (replica, vault, own, log) = (store.replica, try await store.loadState(.vault), try await store.loadState(.own), try await store.allPending)

    await #expect(throws: StoreError.self) {
      try await store.remintRelayingVault(to: newReplica(), forgetting: { $0.kind == Fixture.note }, admitting: { _ in true }, also: { _ in throw AlsoFailure() })
    }

    #expect(store.replica == replica)
    #expect(try await store.loadState(.vault) == vault)
    #expect(try await store.loadState(.own) == own)
    #expect(try await store.allPending == log)
  }
}
