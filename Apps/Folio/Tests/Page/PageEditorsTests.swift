import FolioCore
import Foundation
import Testing

@testable import Folio

@Suite("Open page editors", TestTimeLimit.quick)
@MainActor
struct PageEditorsTests {
  private let workspace: FolioWorkspace
  private let editors: PageEditors

  init() throws {
    workspace = FolioWorkspace(try FolioStore.openInMemory())
    editors = PageEditors(workspace: workspace) { _ in throw CocoaError(.fileNoSuchFile) }
  }

  @Test func shouldShareOneEditorBetweenWindows() async throws {
    let page = try await makePage()
    #expect(editors.model(for: page) === editors.model(for: page))
  }

  @Test func shouldSaveWhenTheLastViewLeavesAndKeepTheUndoSteps() async throws {
    let page = try await makePage()
    let (one, other) = (Task { await editors.show(page) }, Task { await editors.show(page) })
    let model = editors.model(for: page)
    try await until { model.phase == .ready }
    let line = try #require(model.perform { $0.focusEnd() } ? model.rows.last?.id : nil)
    model.type("Words", at: .text(line), selection: 5..<5, typed: false)
    one.cancel()
    await one.value
    other.cancel()
    await other.value
    try await until { try await stored(page) == ["Words"] }
    let again = Task { await editors.show(page) }
    #expect(editors.model(for: page) === model)
    #expect(model.ends.done != nil)
    again.cancel()
  }

  @Test func shouldSaveTheFieldsOfEachViewWithThePage() async throws {
    let page = try await makePage()
    let (one, other) = (UUID(), UUID())
    var saved = [UUID]()
    editors.setFields(of: page, in: one) { saved.append(one) }
    editors.setFields(of: page, in: other) { saved.append(other) }
    await editors.flush(page)
    #expect(Set(saved) == [one, other])
    editors.setFields(of: page, in: one, nil)
    await editors.flush(page)
    #expect(saved.count == 3 && saved.last == other)
  }

  @Test func shouldLetGoOfPagesLeftLongAgo() async throws {
    let page = try await makePage()
    let model = editors.model(for: page)
    try await visit(page)
    for _ in 0..<9 { try await visit(try await makePage()) }
    try await until { editors.model(for: page) !== model }
  }

  @Test func shouldSaveEverythingBeforeTheWorkspaceCloses() async throws {
    let page = try await makePage()
    let view = Task { await editors.show(page) }
    let model = editors.model(for: page)
    try await until { model.phase == .ready }
    let line = try #require(model.perform { $0.focusEnd() } ? model.rows.last?.id : nil)
    model.type("Words", at: .text(line), selection: 5..<5, typed: false)
    await editors.close()
    let kept = try await stored(page)
    #expect(kept == ["Words"])
    view.cancel()
  }

  private func makePage() async throws -> PageID { try await PageWrites(workspace).createPage().page }

  private func visit(_ page: PageID) async throws {
    let view = Task { await editors.show(page) }
    let model = editors.model(for: page)
    try await until { model.phase == .ready }
    view.cancel()
    await view.value
  }

  private func stored(_ page: PageID) async throws -> [String] {
    let tree = try await EditorSaver(workspace).open(page).tree
    return tree.rows().compactMap { tree[$0.id]?.text.plain }
  }

  private func until(_ isTrue: () async throws -> Bool) async throws {
    let clock = ContinuousClock()
    let end = clock.now + .seconds(20)
    while try await !isTrue() {
      try #require(clock.now < end, "It did not happen in time.")
      try await Task.sleep(for: .milliseconds(10))
    }
  }
}
