import Foundation
import NovelForgeCore
import ShadowAppShell
import ShadowStore
import ShadowTestSupport
import Testing

@testable import NovelForge

@MainActor
@Suite("Chapter editor page", TestTimeLimit.standard)
struct ChapterEditorPageTests {
  private struct Fixture {
    let store: VaultStore
    let novel: UUID
    let model: ReaderModel
  }

  private func makeFixture() async throws -> Fixture {
    let store = try NovelForgeStore.openInMemory()
    let novel = try await store.writeDomain { transaction throws(DomainError) in try Library.create(NewNovel(title: "Ashfall"), in: &transaction) }
    let model = ReaderModel(context: NovelContext(store: store, novel: novel), unsavedWork: UnsavedWork())
    _ = await model.startNext()
    return Fixture(store: store, novel: novel, model: model)
  }

  private func body(in fixture: Fixture) async throws -> ChapterContent.Body {
    try await fixture.store.load(ChapterContent.self, ChapterLocator(novel: fixture.novel, chapter: 1)).body
  }

  private func draft(in fixture: Fixture) async throws -> ChapterContent.Draft {
    let draft: ChapterContent.Draft? = if case .draft(let draft) = try await body(in: fixture) { draft } else { nil }
    return try #require(draft, "chapter 1 is not a draft")
  }

  private func editor(_ fixture: Fixture, delay: Duration = .seconds(3600)) async throws -> ChapterEditorModel {
    ChapterEditorModel(chapter: 1, draft: try await draft(in: fixture), service: fixture.model.service, autosaveDelay: delay, maximumWait: delay)
  }

  @Test("should keep the editor open on every keystroke and through an autosave")
  func shouldStayOpenWhileTyping() async throws {
    let fixture = try await makeFixture()
    let editor = try await editor(fixture, delay: .milliseconds(50))
    var shown = [editor.isOpen(editing: true, over: try await body(in: fixture))]

    for letter in "ABCDEFGHIJKLMNOPQRST" {
      editor.text.body.append(letter)
      editor.textChanged()
      shown.append(editor.isOpen(editing: true, over: try await body(in: fixture)))
    }
    let deadline = ContinuousClock.now + .seconds(5)
    while editor.isDirty || editor.status != .idle, ContinuousClock.now < deadline {
      shown.append(editor.isOpen(editing: true, over: try await body(in: fixture)))
      try await Task.sleep(for: .milliseconds(5))
    }
    shown.append(editor.isOpen(editing: true, over: try await body(in: fixture)))

    #expect(!editor.isDirty && editor.status == .idle)
    #expect(try await draft(in: fixture).editable.body == "ABCDEFGHIJKLMNOPQRST")
    #expect(shown.allSatisfy { $0 })
  }

  @Test("should leave a clean editor closed while the author reads")
  func shouldStayClosedWhileReading() async throws {
    let fixture = try await makeFixture()
    let editor = try await editor(fixture)

    #expect(!editor.isOpen(editing: false, over: try await body(in: fixture)))
  }

  @Test("should open the editor without editing while unsaved edits wait on a conflict")
  func shouldOpenOverAConflict() async throws {
    let fixture = try await makeFixture()
    let editor = try await editor(fixture)
    _ = try await fixture.model.service.importDraft(chapter: 1, prose: "Theirs.", base: nil)

    editor.text.body = "Mine."
    _ = await editor.save()

    #expect(editor.status == .conflict)
    #expect(editor.isOpen(editing: false, over: try await body(in: fixture)))
  }

  @Test("should keep unsaved edits open over a chapter that turned final, and close a clean editor")
  func shouldOpenOverAFinalChapterOnlyWithUnsavedEdits() async throws {
    let fixture = try await makeFixture()
    let editor = try await editor(fixture)
    let novel = fixture.novel
    try await fixture.store.write { transaction in
      _ = try FinalChapterRecord(novel: novel, chapter: 1, canon: Canon(body: "Canon.")).create(in: &transaction)
    }
    editor.reconcileFinal()
    let final = try await body(in: fixture)

    #expect(!editor.isOpen(editing: true, over: final))
    editor.text.body = "Typed too late."
    #expect(editor.isOpen(editing: true, over: final))
    #expect(editor.isOpen(editing: false, over: final))
  }
}
