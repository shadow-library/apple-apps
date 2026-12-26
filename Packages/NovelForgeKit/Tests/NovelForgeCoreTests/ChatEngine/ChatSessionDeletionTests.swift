import Foundation
import GRDB
import ShadowAI
import ShadowCore
import ShadowJobs
import ShadowStore
import ShadowTestSupport
import Testing

@testable import NovelForgeCore

private typealias World = EngineWorld

private enum Deletion {
  static let reply = World.reply(("reply", World.text("Done — I noted it.")), ("changeSet", "[\(World.maraThief)]"))

  /// The rows of every `nf_local_*` table that name `session` or `novel`, or one of `turns`, by table.
  static func localRows(session: UUID? = nil, novel: UUID? = nil, turns: [UUID] = [], in store: VaultStore) async throws -> [String: Int] {
    try await store.read { transaction in
      let database = transaction.database
      var rows = [String: Int]()
      let tables = try String.fetchAll(database, sql: "SELECT name FROM sqlite_master WHERE type = 'table' AND name LIKE 'nf_local_%'")
      for table in tables {
        let columns = Set(try database.columns(in: table).map(\.name))
        var conditions = [String]()
        var arguments = StatementArguments()
        for (column, ids) in [("session", session.map { [$0] } ?? []), ("novel", novel.map { [$0] } ?? []), ("turn", turns)] where columns.contains(column) {
          for id in ids {
            conditions.append("\(column) = ?")
            arguments += [id]
          }
        }
        guard !conditions.isEmpty else { continue }
        let count = try Int.fetchOne(database, sql: "SELECT COUNT(*) FROM \(table) WHERE \(conditions.joined(separator: " OR "))", arguments: arguments) ?? 0
        if count > 0 { rows[table] = count }
      }
      return rows
    }
  }

  static func assistantReplies(in store: VaultStore) async throws -> Int {
    try await store.read { transaction in
      try ChatMessageRecord.listing(in: transaction).entries.map(\.record).filter { $0.role == .known(.assistant) }.count
    }
  }
}

// AGENTS.md: a deleted session leaves nothing behind; a chat deleted while its turn runs changes nothing of the novel
@Suite("Chat session deletion mid-turn", TestTimeLimit.standard)
struct ChatSessionDeletionTests {
  @Test func shouldStageAndAppendNothingOfAChatDeletedHereWhileItsTurnRan() async throws {
    let book = try await World.book()
    let released = Signal()
    let engine = try await World.engine(book.store, provider: ScriptedModelProvider(calls: [Deletion.reply]), turnsWait: released)
    let handle = try await engine.send(World.message, session: World.session, novel: book.novel)

    try await book.store.deleteChatSession(World.session, novel: book.novel)
    released.raise()

    #expect(await handle.outcome() == .cancelled)
    #expect(try await World.proposalCount(in: book.store) == 0)
    #expect(try await book.entity("mara")?.status != "thief")
    #expect(try await Deletion.assistantReplies(in: book.store) == 0)
    #expect(try await book.store.chatCallInspection(reply: handle.turn) == nil)
    #expect(try await Deletion.localRows(session: World.session, turns: [handle.turn], in: book.store).isEmpty)
  }

  @Test func shouldClearWhatThisDeviceKeptOfAChatDeletedElsewhereWhileItsTurnRan() async throws {
    let book = try await World.book()
    let released = Signal()
    let engine = try await World.engine(book.store, provider: ScriptedModelProvider(calls: [Deletion.reply]), turnsWait: released)
    let handle = try await engine.send(World.message, session: World.session, novel: book.novel)
    #expect(try await World.localTurn(handle.turn, in: book.store) != nil)

    try await book.run { _ = try ChatSessionRecord.remove(id: World.session, in: &$0) }
    released.raise()

    #expect(await handle.outcome() == .cancelled)
    #expect(try await World.proposalCount(in: book.store) == 0)
    #expect(try await book.entity("mara")?.status != "thief")
    #expect(try await Deletion.assistantReplies(in: book.store) == 0)
    #expect(try await Deletion.localRows(session: World.session, turns: [handle.turn], in: book.store).isEmpty)
  }

  @Test func shouldStopTheTurnOfTheChatBeingDeleted() async throws {
    let book = try await World.book()
    let released = Signal()
    let provider = ScriptedModelProvider(calls: [Deletion.reply])
    let engine = try await World.engine(book.store, provider: provider, turnsWait: released)
    let handle = try await engine.send(World.message, session: World.session, novel: book.novel)

    engine.cancel(session: UUID())
    #expect(try await engine.activity(session: World.session) == .running(try #require(try await World.localTurn(handle.turn, in: book.store))))
    try await book.store.deleteChatSession(World.session, novel: book.novel)
    engine.cancel(session: World.session)
    released.raise()

    #expect(await handle.outcome() == .cancelled)
    #expect(try await World.proposalCount(in: book.store) == 0)
    #expect(try await Deletion.localRows(session: World.session, turns: [handle.turn], in: book.store).isEmpty)
  }

  @Test func shouldTakeNoMessageIntoAChatDeletedBeforeTheTurnBegan() async throws {
    let book = try await World.book()
    let engine = try await World.engine(book.store, provider: ScriptedModelProvider(calls: [Deletion.reply]))
    try await book.run { _ = try ChatSessionRecord.remove(id: World.session, in: &$0) }

    await #expect(throws: ChatTurnError.self) { _ = try await engine.send(World.message, session: World.session, novel: book.novel) }
    #expect(try await World.messages(in: book.store).isEmpty)
    #expect(try await Deletion.localRows(session: World.session, in: book.store).isEmpty)
  }

  @Test func shouldInterruptEveryRunningTurnAndReturnOnceItEnded() async throws {
    let book = try await World.book()
    let provider = ScriptedModelProvider(calls: [[.delay(.seconds(600))] + Deletion.reply])
    let engine = try await World.engine(book.store, provider: provider)
    let handle = try await engine.send(World.message, session: World.session, novel: book.novel)
    try await World.eventually("the model call is under way") { !provider.requests.isEmpty }

    await engine.stopRunning()

    #expect(await handle.outcome() == .interrupted)
    #expect(try await World.localTurn(handle.turn, in: book.store)?.state == .pending)
    #expect(try await engine.activity(session: World.session) != .running(try #require(try await World.localTurn(handle.turn, in: book.store))))
  }

  // A turn still being prepared has no run to wait for yet; a cancelled caller waits for it all the same, and never by polling
  @Test func shouldWaitForATurnStillBeingPreparedEvenForACancelledCaller() async throws {
    let book = try await World.book()
    let (entered, routed, stopped) = (Signal(), Signal(), Signal())
    let router = try await CompactionWorld.router(ScriptedModelProvider(calls: [Deletion.reply]), store: book.store)
    let engine = ChatTurnEngine(
      store: book.store,
      router: {
        entered.raise()
        await routed.wait()
        return router
      }, consent: CompactionWorld.consent, upkeep: RecordedUpkeep().seam, leases: LeaseClock(trusted: nil))
    let sending = Task { try await engine.send(World.message, session: World.session, novel: book.novel) }
    await entered.wait()

    let stopping = Task {
      withUnsafeCurrentTask { $0?.cancel() }
      await engine.stopRunning()
      stopped.raise()
    }
    try await Task.sleep(for: .milliseconds(200))
    #expect(!stopped.isRaised)
    routed.raise()
    await stopping.value

    let handle = try await sending.value
    #expect(await handle.outcome() == .interrupted)
    #expect(try await World.localTurn(handle.turn, in: book.store)?.state == .pending)
  }
}

// AGENTS.md: `nf_local_*` tables are cleared with their owner, so a deleted session or novel leaves nothing behind
@Suite("Chat local cleanup", TestTimeLimit.standard)
struct ChatLocalCleanupTests {
  @Test func shouldForgetTheInspectorRowsOfAChatDeletedElsewhereThatOnlyTheInspectorStillNames() async throws {
    let book = try await World.book()
    let engine = try await World.engine(book.store, provider: ScriptedModelProvider(calls: [World.reply(("reply", World.text("Noted.")))]))
    let reply = try World.reply(of: await engine.send("One.", session: World.session, novel: book.novel).outcome())
    try await book.run { transaction in
      try ChatContextExchangeLog.forget(session: World.session, in: transaction.database)
      try LocalSessionNamings.forget(session: World.session, in: transaction.database)
    }
    #expect(try await book.store.chatCallInspection(reply: reply) != nil)

    try await book.run { _ = try ChatSessionRecord.remove(id: World.session, in: &$0) }
    #expect(try await book.store.forgetRemovedLocalChats() == [World.session])
    #expect(try await book.store.chatCallInspection(reply: reply) == nil)
    #expect(try await Deletion.localRows(session: World.session, in: book.store).isEmpty)
  }

  @Test func shouldLeaveNoLocalRowNamingAForgottenNovel() async throws {
    let book = try await World.book(workspace: true)
    let novel = book.novel
    let engine = try await World.engine(book.store, provider: ScriptedModelProvider(calls: [World.reply(("reply", World.text("Noted.")))]))
    _ = try World.reply(of: await engine.send("One.", session: World.session, novel: novel).outcome())
    let head = try #require(try await book.head(3))
    let content = try #require(try await book.draftContent(3))
    try await book.run { transaction in
      try DraftWorkingCopy(novel: novel, chapter: 3, base: head, content: content).save(in: transaction.database)
      try PendingActions.record(proposal: UUID(), novel: novel, actions: [0], at: Date(), in: transaction.database)
    }
    #expect(!(try await Deletion.localRows(session: World.session, novel: novel, in: book.store).isEmpty))

    try await book.store.forgetLocalState(novel: novel)
    #expect(try await Deletion.localRows(session: World.session, novel: novel, in: book.store).isEmpty)
  }

  @Test func shouldKeepAnUnsentMessageOnlyUntilItIsSentOrItsOwnerIsDeleted() async throws {
    let book = try await World.book()
    let (store, novel) = (book.store, book.novel)
    let passage = ChatTurnPassage(chapter: 1, draftId: "draft", revision: 2, start: 0, end: 4, passageHash: "hash", quote: "Mara", comment: "Colder.")
    let draft = ComposerDraft(text: "What if Mara ", passages: [ComposerDraft.Passage(passage: passage, firstParagraph: 1, lastParagraph: 1)])
    try await store.keepComposerDraft(draft, for: .session(World.session), novel: novel)
    try await store.keepComposerDraft(ComposerDraft(text: "An opening", passages: []), for: .opening, novel: novel)
    #expect(try await store.composerDraft(for: .session(World.session), novel: novel) == draft)
    #expect(try await store.composerDraft(for: .opening, novel: novel)?.text == "An opening")

    try await store.keepComposerDraft(.empty, for: .opening, novel: novel)
    #expect(try await store.composerDraft(for: .opening, novel: novel) == nil)

    try await store.deleteChatSession(World.session, novel: novel)
    try await store.keepComposerDraft(draft, for: .session(World.session), novel: novel)
    #expect(try await store.composerDraft(for: .session(World.session), novel: novel) == nil)

    try await store.keepComposerDraft(draft, for: .opening, novel: novel)
    #expect(try await store.forgetRemovedLocalChats().isEmpty)
    try await store.forgetLocalState(novel: novel)
    #expect(try await store.composerDraft(for: .opening, novel: novel) == nil)
  }

  @Test func shouldForgetANovelWhoseDerivedChatsAreGone() async throws {
    let book = try await World.book()
    let engine = try await World.engine(book.store, provider: ScriptedModelProvider(calls: [World.reply(("reply", World.text("Noted.")))]))
    _ = try World.reply(of: await engine.send("One.", session: World.session, novel: book.novel).outcome())
    try await book.tamper("DROP TABLE \(ChatSessionState.databaseTableName)")

    try await book.store.forgetLocalState(novel: book.novel)
    #expect(try await Deletion.localRows(novel: book.novel, in: book.store).isEmpty)
  }
}
