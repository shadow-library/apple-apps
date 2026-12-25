import Foundation
import ShadowAI
import ShadowCore
import ShadowStore
import ShadowSync
import ShadowTestSupport
import Testing

@testable import NovelForgeCore
@testable import ShadowJobs

@Suite("Deleting a novel", TestTimeLimit.standard)
struct NovelRemovalTests {
  private static let novel = SchemaFixture.novel
  private static let other = SchemaFixture.otherNovel

  private static func names(_ novel: UUID, _ store: VaultStore) async throws -> Bool {
    let id = Data(novel.uuidString.lowercased().utf8)
    return try await store.read { transaction in
      var isNamed = false
      try transaction.forEachStateBytes { bytes in
        isNamed = bytes.range(of: id) != nil
        return !isNamed
      }
      return isNamed
    }
  }

  private static func send(from sender: VaultStore, to receiver: VaultStore) async throws {
    _ = try await receiver.applyRemote(try await sender.pendingChanges(limit: Int.max).map(\.line))
  }

  private static func archive(_ novel: UUID, in store: VaultStore) async throws {
    try await store.writeDomain { transaction throws(DomainError) in try Library.archive(novel: novel, in: &transaction) }
  }

  private static func fill(_ novel: UUID, in store: VaultStore) async throws {
    _ = try await store.write { transaction in try NovelRecord(id: novel, name: "Ember", title: "Ember", themes: ["loss"]).create(in: &transaction) }
    _ = try await store.write { transaction in
      _ = try EntityRecord(novel: novel, entity: "aria", type: .known(.character), name: "Aria").create(in: &transaction)
      _ = try VolumeRecord(novel: novel, volume: "one", ordinal: 1, title: "Book One").create(in: &transaction)
      _ = try AuthorNotesRecord(novel: novel, content: AuthorNotesContent(text: "Keep the tide.")).create(in: &transaction)
      _ = try FinalChapterRecord(novel: novel, chapter: 1, canon: Canon(title: "Ash", body: "One two three.", summary: "Start")).finalize(in: &transaction)
    }
    let session = try await store.createChatSession(novel: novel).id
    let job = NovelJobRequest(kind: .generate, novel: novel, chapter: 1, fingerprint: "f1")
    _ = try await store.write { transaction in
      _ = try ChatMessageRecord(novel: novel, session: session, role: .user, content: "What next?").append(in: &transaction)
      return try job.enqueue(replica: store.replica, now: LeaseInstant(date: EngineClock.epoch, source: .device), in: &transaction)
    }
  }

  @Test func shouldLeaveNothingOfTheNovelAndKeepEveryOther() async throws {
    let reconciler = try Projection.reconciler()
    let store = try Projection.store(reconciler)
    try await Self.fill(Self.other, in: store)
    let untouched = try await Projection.derived(reconciler, in: store)
    try await Self.fill(Self.novel, in: store)
    #expect(try await Self.names(Self.novel, store))

    try await Self.archive(Self.novel, in: store)
    try await store.deleteNovel(Self.novel)

    #expect(try await !Self.names(Self.novel, store))
    #expect(try await Self.names(Self.other, store))
    #expect(try await store.read { try Library.novel(Self.novel, in: $0) } == nil)
    try await Projection.expectNoFaults(in: store)
    let comparison = try await Projection.compare(reconciler, in: store)
    #expect(comparison.incremental == comparison.rebuilt)
    #expect(comparison.incremental == untouched)
  }

  @Test func shouldRefuseANovelThatIsNotArchivedOrNotThere() async throws {
    let store = try NovelForgeStore.openInMemory()
    try await Self.fill(Self.novel, in: store)

    await #expect(throws: DomainError.novelNotArchived(Self.novel)) { try await store.deleteNovel(Self.novel) }
    await #expect(throws: DomainError.novelNotFound(Self.other)) { try await store.deleteNovel(Self.other) }
    #expect(try await store.read { try Library.novel(Self.novel, in: $0) } != nil)

    try await Self.archive(Self.novel, in: store)
    try await store.deleteNovel(Self.novel)
    await #expect(throws: DomainError.novelNotFound(Self.novel)) { try await store.deleteNovel(Self.novel) }
  }

  @Test func shouldDeleteOnEveryDeviceWhatWasWrittenBeforeItHeardOfTheDeletion() async throws {
    let (here, there) = (try NovelForgeStore.openInMemory(), try NovelForgeStore.openInMemory())
    try await Self.fill(Self.novel, in: here)
    try await Self.archive(Self.novel, in: here)
    try await Self.send(from: here, to: there)

    try await here.deleteNovel(Self.novel)
    _ = try await there.write { transaction in
      _ = try EntityRecord(novel: Self.novel, entity: "late", type: .known(.character), name: "Late").create(in: &transaction)
    }
    let session = try await there.createChatSession(novel: Self.novel).id
    try await there.writeDomain { transaction throws(DomainError) in try Library.edit(novel: Self.novel, changing { $0.theme = .set("grief") }, in: &transaction) }
    try await Self.send(from: there, to: here)
    try await Self.send(from: here, to: there)
    #expect(try await Self.names(Self.novel, here), "the late entry arrived without its novel")
    #expect(try await here.read { try Library.novel(Self.novel, in: $0) } == nil)

    #expect(try await here.sweepDeletedNovels())
    try await Self.send(from: here, to: there)
    #expect(try await there.read { try $0.state(of: NovelForgeKey.chatSession(session), scope: .own) }.map { if case .purged = $0 { true } else { false } } == false)
    #expect(try await there.sweepDeletedNovels(), "only a device itself clears what it wrote")
    try await Self.send(from: there, to: here)

    for store in [here, there] {
      #expect(try await !Self.names(Self.novel, store))
      #expect(try await !store.sweepDeletedNovels())
    }
  }

  @Test func shouldSweepNothingInALibraryThatNeverDeletedANovel() async throws {
    let store = try NovelForgeStore.openInMemory()
    try await Self.fill(Self.novel, in: store)
    let before = try await store.pendingChanges(limit: Int.max).count

    #expect(try await !store.sweepDeletedNovels())
    #expect(try await store.pendingChanges(limit: Int.max).count == before)
  }

  @Test func shouldFreeTheNovelsImagesAndRefuseItsArchiveAfterwards() async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: "nf-removal-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let clock = EngineClock()
    let store = try NovelForgeStore.open(at: directory.appending(path: "main.sqlite"), wallClock: clock.function)
    try await Self.fill(Self.novel, in: store)
    try await Self.fill(Self.other, in: store)
    let images = try NovelImages(store: store)
    let own = try await images.put(ImageFixtures.png, in: .cover, of: Self.novel)
    let kept = try await images.put(ImageFixtures.jpeg, in: .cover, of: Self.other)
    let archive = try await store.exportProject(novel: Self.novel, appVersion: "1.0")
    let file = directory.appending(path: archive.filename)
    try archive.bytes.write(to: file)
    clock.advance(7200)

    try await Self.archive(Self.novel, in: store)
    try await store.deleteNovel(Self.novel)

    #expect(await images.localURL(of: own) == nil)
    #expect(await images.localURL(of: kept) != nil)
    let contents = try ProjectArchiveReader.read(file, extractingInto: directory.appending(path: "work"))
    await #expect(throws: ProjectArchiveError.novelDeletedHere(Self.novel)) { try await store.importProject(contents) }
  }

  @Test(arguments: [true, false])
  func shouldAppendNothingOfATurnRunningAsItsNovelIsDeleted(isStoppedFirst: Bool) async throws {
    let book = try await EngineWorld.book()
    let released = Signal()
    let reply = EngineWorld.reply(("reply", EngineWorld.text("Done.")), ("changeSet", "[\(EngineWorld.maraThief)]"))
    let engine = try await EngineWorld.engine(book.store, provider: ScriptedModelProvider(calls: [reply]), turnsWait: released)
    let handle = try await engine.send(EngineWorld.message, session: EngineWorld.session, novel: book.novel)

    try await engine.cancel(novel: Self.other)
    guard case .running = try await engine.activity(session: EngineWorld.session) else { throw EngineFixtureError(description: "another novel's deletion stopped this turn") }
    if isStoppedFirst { try await engine.cancel(novel: book.novel) }
    try await Self.archive(book.novel, in: book.store)
    try await book.store.deleteNovel(book.novel)
    released.raise()

    #expect(await handle.outcome() == .cancelled)
    #expect(try await book.store.read { try $0.states(ofKind: NovelForgeKind.chatMessage.entityKind).allSatisfy { if case .purged = $0.state { true } else { false } } })
    #expect(try await !book.store.sweepDeletedNovels())
  }

  @Test func shouldStopARunningJobAndDeleteItWithItsAttempt() async throws {
    let world = try await JobEngineWorld(provider: ScriptedModelProvider(calls: [JobEngineWorld.frozen]))
    let engine = try world.engine()
    let job = try await world.request(engine).ref
    let handle = try await engine.run(job: job)
    try await world.waitForRequests(1)

    try await engine.stopWork(on: world.novel)
    #expect(await handle.result == .interrupted)
    try await Self.archive(world.novel, in: world.store)
    try await world.store.deleteNovel(world.novel)

    #expect(try await world.store.read { try JobRecords.read(job, in: $0).record } == nil)
    #expect(try await world.store.read { try AttemptRecords.read(handle.attempt, in: $0).record } == nil)
    #expect(try await engine.interruptedRuns().isEmpty)
    try await engine.settleStoppedAttempts()
    #expect(try await world.localRuns().isEmpty)
    #expect(try await world.ledgerIDs().count == 1, "the call was paid for")
  }
}
