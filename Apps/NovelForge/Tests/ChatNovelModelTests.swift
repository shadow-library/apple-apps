import Foundation
import NovelForgeCore
import ShadowAI
import ShadowAppShell
import ShadowStore
import ShadowTestSupport
import Testing

@testable import NovelForge

@MainActor
@Suite("ChatNovelModel", TestTimeLimit.standard)
struct ChatNovelModelTests {
  @Test("should start a chat from its first message and open it")
  func shouldStartAChatFromItsFirstMessage() async throws {
    let world = try await ChatWorld.make([ChatScript.reply("Hello.")])
    let model = ChatNovelModel(context: world.context, engine: world.engine)
    let observing = Task { await model.observe() }
    defer { observing.cancel() }
    try await ChatWait.until("the chats load") { model.state.value != nil }
    #expect(model.current == nil)
    #expect(model.novelTitle == "Ashfall")

    model.draft = "Who is Mara?"
    await model.startDraft()

    let session = try #require(model.current)
    #expect(model.draft.isEmpty)
    let opened = model.session(session)
    #expect(opened === model.session(session))
    let reading = Task { await opened.observe() }
    defer { reading.cancel() }
    try await ChatWait.until("the reply lands") { opened.lastReply?.content == "Hello." }
    try await ChatWait.until("History lists the chat") { model.state.value?.active.sessions.value?.map(\.state.session) == [session] }
  }

  @Test("should rename, archive, unarchive and delete a chat")
  func shouldRenameArchiveUnarchiveAndDeleteAChat() async throws {
    let world = try await ChatWorld.make()
    let model = ChatNovelModel(context: world.context, engine: world.engine)
    let observing = Task { await model.observe() }
    defer { observing.cancel() }
    let older = try await world.session()
    let session = try await world.session()
    try await ChatWait.until("the chats load") { model.overviews.count == 2 }
    model.open(session)
    #expect(model.current == session)

    model.beginRename(session)
    model.renameText = "  Harbour plot  "
    model.renaming = nil
    await model.commitRename(session)
    try await ChatWait.until("the title changes") { model.title(of: session) == "Harbour plot" }

    model.beginRename(session)
    #expect(model.renameText == "Harbour plot")
    model.renameText = "   "
    model.renaming = nil
    await model.commitRename(session)
    try await ChatWait.until("the title clears") { model.title(of: session) == String(localized: "New Chat", table: "Chat") }

    await model.setArchived(session, true)
    try await ChatWait.until("the chat is archived") { model.isArchived(session) }
    #expect(model.current == session)
    await model.setArchived(session, false)
    try await ChatWait.until("the chat is active again") { !model.isArchived(session) }
    #expect(model.current == session)

    model.deleting = session
    model.deleting = nil
    await model.confirmDelete(session)
    try await ChatWait.until("the chat is gone") { model.overview(of: session) == nil }
    #expect(model.current == older)
    #expect(model.failure == nil)
  }

  @Test("should open the opening composer for a new chat and fall back to the newest active chat")
  func shouldOpenTheOpeningComposerForANewChat() async throws {
    let world = try await ChatWorld.make()
    let model = ChatNovelModel(context: world.context, engine: world.engine)
    let observing = Task { await model.observe() }
    defer { observing.cancel() }
    let session = try await world.session()
    try await ChatWait.until("the chats load") { model.current == session }

    model.newChat()
    #expect(model.current == nil)
    model.open(UUID())
    #expect(model.current == session)
  }

  @Test("should report a session operation on a deleted chat")
  func shouldReportAnOperationOnADeletedChat() async throws {
    let world = try await ChatWorld.make()
    let model = ChatNovelModel(context: world.context, engine: world.engine)
    let session = try await world.session()
    try await world.store.deleteChatSession(session, novel: world.novel)

    await model.setArchived(session, true)

    #expect(model.failure?.error.detail == "CHT_001")
  }

  @Test("should stop the turn of a chat deleted while it runs, so nothing of it lands")
  func shouldStopTheTurnOfADeletedChat() async throws {
    let world = try await ChatWorld.make([ChatScript.paused("Thinking", then: " it over.", for: .seconds(600))])
    let model = ChatNovelModel(context: world.context, engine: world.engine)
    let session = try await world.session()
    let turn = try await world.engine.send("Who is Mara?", session: session, novel: world.novel)
    try await ChatWait.until("the reply streams") { !world.provider.requests.isEmpty }
    let ended = TurnEnd()
    Task { ended.outcome = await turn.outcome() }

    await model.confirmDelete(session)

    try await ChatWait.until("the turn ends") { ended.outcome != nil }
    #expect(ended.outcome == .cancelled)
    #expect(model.failure == nil)
    let replies = try await world.store.read { transaction in
      try ChatMessageRecord.listing(in: transaction).entries.map(\.record).filter { $0.role == .known(.assistant) }
    }
    #expect(replies.isEmpty)
  }
}

@MainActor
private final class TurnEnd {
  var outcome: ChatTurnOutcome?
}
