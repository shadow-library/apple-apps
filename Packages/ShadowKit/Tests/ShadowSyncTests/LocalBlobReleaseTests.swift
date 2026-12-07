import Foundation
import GRDB
import ShadowCore
import ShadowStore
import ShadowTestSupport
import Testing

@testable import ShadowSync

@Suite("Local blob release", TestTimeLimit.standard)
struct LocalBlobReleaseTests {
  private static let hour = Duration.seconds(3_600)
  private static let note = ReplicaFixture.kind("note")
  private static let draft = ReplicaFixture.kind("draft")
  private static let shapes = SyncKernelSchema.registry(
    version: 3,
    adding: [
      EntitySchema(kind: BlobFixture.receipt, shape: .record(fields: ["image": .register, "removed": .register]), syncClass: .general),
      EntitySchema(kind: note, shape: .appended, syncClass: .general),
      EntitySchema(kind: draft, shape: .revisioned(fields: [:], marks: [], retention: .keepAll), syncClass: .general),
    ])

  private static func execute(_ sql: String, _ arguments: StatementArguments = [], on harness: SyncHarness) async throws {
    try await harness.store.write { transaction in try transaction.database.execute(sql: sql, arguments: arguments) }
  }

  private static func file(_ id: BlobID, of harness: SyncHarness) throws -> URL {
    try #require(harness.store.blobDirectory).appending(path: id.description)
  }

  private static func exists(_ url: URL) -> Bool {
    FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
  }

  @Test("should free the blobs nothing names and keep every one a record names, removed records included")
  func shouldFreeOnlyUnnamedBlobs() async throws {
    let peers = try await BlobPeers.make(0)
    let local = try peers.open("local")
    let blobs = try local.blobs
    let kept = try await blobs.put(BlobFixture.content(100, seed: 1))
    let replaced = try await blobs.put(BlobFixture.content(200, seed: 2))
    let stray = try await blobs.put(BlobFixture.content(300, seed: 3))
    let flagged = try await blobs.put(BlobFixture.content(400, seed: 4))
    try await local.setImage("r1", kept)
    try await local.setImage("r2", replaced)
    try await local.setImage("r2", nil)
    try await local.setImage("r3", flagged)
    try await local.setRemoved("r3", true)

    let release = try await blobs.releaseUnnamed(olderThan: .zero)

    #expect(release == .released(count: 2, bytes: 500))
    #expect(try await blobs.localURL(of: kept) != nil)
    #expect(try await blobs.localURL(of: flagged) != nil)
    #expect(try await blobs.localURL(of: replaced) == nil)
    #expect(try await blobs.status(of: stray) == nil)
    #expect(!Self.exists(try Self.file(replaced, of: local)))
    #expect(!Self.exists(try Self.file(stray, of: local)))
  }

  @Test("should keep a put younger than the minimum age, whose record may still be on its way")
  func shouldKeepAYoungPut() async throws {
    let peers = try await BlobPeers.make(0)
    let local = try peers.open("local")
    let blobs = try local.blobs
    let young = try await blobs.put(BlobFixture.content(64, seed: 5))

    #expect(try await blobs.releaseUnnamed(olderThan: Self.hour) == .released(count: 0, bytes: 0))
    #expect(try await blobs.localURL(of: young) != nil)

    peers.clock.set(SyncFixture.start.addingTimeInterval(7_200))
    #expect(try await blobs.releaseUnnamed(olderThan: Self.hour) == .released(count: 1, bytes: 64))
    #expect(try await blobs.localURL(of: young) == nil)
  }

  @Test("should leave a store that has joined sync to the collector and remove nothing")
  func shouldDeferToSync() async throws {
    let peers = try await BlobPeers.make(1)
    let blobs = try peers[0].blobs
    let unnamed = try await blobs.put(BlobFixture.content(80, seed: 6))
    try await peers.settle()

    #expect(try await blobs.releaseUnnamed(olderThan: .zero) == .managedBySync)
    #expect(try await blobs.localURL(of: unnamed) != nil)
    #expect(try await blobs.status(of: unnamed) == .stored)
  }

  @Test("should free nothing more when run again")
  func shouldBeIdempotent() async throws {
    let peers = try await BlobPeers.make(0)
    let local = try peers.open("local")
    let blobs = try local.blobs
    _ = try await blobs.put(BlobFixture.content(32, seed: 7))

    #expect(try await blobs.releaseUnnamed(olderThan: .zero) == .released(count: 1, bytes: 32))
    #expect(try await blobs.releaseUnnamed(olderThan: .zero) == .released(count: 0, bytes: 0))
  }

  @Test("should drop the row a stopped run left without its file and never touch a file no row records")
  func shouldFinishAnInterruptedRun() async throws {
    let peers = try await BlobPeers.make(0)
    let local = try peers.open("local")
    let blobs = try local.blobs
    let interrupted = try await blobs.put(BlobFixture.content(48, seed: 8))
    try FileManager.default.removeItem(at: try Self.file(interrupted, of: local))
    let unrecorded = try #require(BlobID(String(repeating: "f7", count: 32)))
    try Data("left by someone else".utf8).write(to: try Self.file(unrecorded, of: local))

    #expect(try await blobs.releaseUnnamed(olderThan: .zero) == .released(count: 0, bytes: 0))
    #expect(try await blobs.status(of: interrupted) == nil)
    #expect(Self.exists(try Self.file(unrecorded, of: local)))
  }

  @Test("should report the held blobs among the ids asked about in one read")
  func shouldReportHeldBlobs() async throws {
    let peers = try await BlobPeers.make(0)
    let local = try peers.open("local")
    let blobs = try local.blobs
    let present = try await blobs.put(BlobFixture.content(16, seed: 9))
    let gone = try await blobs.put(BlobFixture.content(16, seed: 10))
    try FileManager.default.removeItem(at: try Self.file(gone, of: local))
    let unknown = try #require(BlobID(String(repeating: "e8", count: 32)))

    #expect(try await blobs.held(among: [present, gone, unknown]) == [present])
    #expect(try await blobs.held(among: []) == [])
  }

  @Test("should keep a blob named only by a record or a line this registry cannot read")
  func shouldKeepBlobsNamedByUnreadableState() async throws {
    let peers = try await BlobPeers.make(0)
    let local = try peers.open("local")
    let blobs = try local.blobs
    let inRecord = try await blobs.put(BlobFixture.content(10, seed: 11))
    let inLine = try await blobs.put(BlobFixture.content(20, seed: 12))
    let stray = try await blobs.put(BlobFixture.content(30, seed: 13))
    try await Self.execute(
      "INSERT INTO foreign_record (scope, bytes, kind, key, role) VALUES (0, ?, 'later_kind', 'k1', 0)", [Data("{\"cover\":\"\(inRecord)\"}".utf8)], on: local)
    try await Self.execute("INSERT INTO opaque_line (scope, bytes) VALUES (1, ?)", [Data("{\"op\":\"later\",\"blob\":\"\(inLine)\"}".utf8)], on: local)

    #expect(try await blobs.releaseUnnamed(olderThan: .zero) == .released(count: 1, bytes: 30))
    #expect(try await blobs.localURL(of: inRecord) != nil)
    #expect(try await blobs.localURL(of: inLine) != nil)
    #expect(try await blobs.localURL(of: stray) == nil)
  }

  @Test("should keep a blob named only by an appended item or by a revision that is no longer the head")
  func shouldKeepBlobsNamedByItemsAndRevisions() async throws {
    let peers = try await BlobPeers.make(0, registry: Self.shapes)
    let local = try peers.open("local")
    let blobs = try local.blobs
    let appended = try await blobs.put(BlobFixture.content(10, seed: 14))
    let earlier = try await blobs.put(BlobFixture.content(20, seed: 15))
    let stray = try await blobs.put(BlobFixture.content(30, seed: 16))
    let draft = EntityRef(kind: Self.draft, key: ReplicaFixture.key("d1"))
    try await local.store.write { transaction in
      _ = try transaction.append(EntityRef(kind: Self.note, key: ReplicaFixture.key("n1")), item: ["image": .string(appended.description)])
      _ = try transaction.revise(draft, body: ["image": .string(earlier.description)])
      _ = try transaction.revise(draft, body: ["image": .string("")])
    }

    #expect(try await blobs.releaseUnnamed(olderThan: .zero) == .released(count: 1, bytes: 30))
    #expect(try await blobs.localURL(of: appended) != nil)
    #expect(try await blobs.localURL(of: earlier) != nil)
    #expect(try await blobs.localURL(of: stray) == nil)
  }

  @Test("should leave the blobs to sync once the store has begun to join it, though no blob has moved yet")
  func shouldDeferWhileClaiming() async throws {
    let peers = try await BlobPeers.make(0)
    let local = try peers.open("local")
    let blobs = try local.blobs
    let unnamed = try await blobs.put(BlobFixture.content(40, seed: 17))
    let replica = local.store.replica
    try await local.store.write { transaction in try ReplicaLifecyclePhase.claiming(replica: replica, previous: nil).save(transaction.database) }

    #expect(try await blobs.releaseUnnamed(olderThan: .zero) == .managedBySync)
    #expect(try await blobs.localURL(of: unnamed) != nil)
  }

  @Test("should leave the blobs to sync when one of them came from another device, though the store looks fresh")
  func shouldDeferWithAFetchedBlob() async throws {
    let peers = try await BlobPeers.make(0)
    let local = try peers.open("local")
    let blobs = try local.blobs
    let fetched = try await blobs.put(BlobFixture.content(40, seed: 18))
    let unnamed = try await blobs.put(BlobFixture.content(50, seed: 19))
    try await Self.execute("UPDATE sync_blob SET state = 'cached' WHERE id = ?", [fetched.description], on: local)

    #expect(try await blobs.releaseUnnamed(olderThan: .zero) == .managedBySync)
    #expect(try await blobs.localURL(of: unnamed) != nil)
  }

  @Test("should free nothing when the store cannot tell whether it ever joined sync")
  func shouldDeferWithoutALifecycle() async throws {
    let peers = try await BlobPeers.make(0)
    let local = try peers.open("local")
    let blobs = try local.blobs
    let unnamed = try await blobs.put(BlobFixture.content(40, seed: 20))
    try await Self.execute("DROP TABLE sync_replica_lifecycle", on: local)

    #expect(try await blobs.releaseUnnamed(olderThan: .zero) == .managedBySync)
    #expect(try await blobs.localURL(of: unnamed) != nil)
  }

  @Test("should keep a put whose time is later than the clock after the clock went back")
  func shouldKeepPutsAfterTheClockWentBack() async throws {
    let peers = try await BlobPeers.make(0)
    let local = try peers.open("local")
    let blobs = try local.blobs
    let put = try await blobs.put(BlobFixture.content(40, seed: 21))

    peers.clock.set(SyncFixture.start.addingTimeInterval(-7_200))

    #expect(try await blobs.releaseUnnamed(olderThan: Self.hour) == .released(count: 0, bytes: 0))
    #expect(try await blobs.localURL(of: put) != nil)
  }
}
