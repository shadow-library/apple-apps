import FolioCore
import Foundation
import Testing

@testable import Folio

@Suite("Search model", TestTimeLimit.quick)
@MainActor
struct SearchModelTests {
  private func workspace(_ titles: [String]) async throws -> FolioWorkspace {
    let workspace = FolioWorkspace(try FolioStore.openInMemory())
    for title in titles { _ = try await PageWrites(workspace).createPage(PageDraft(title: title)) }
    return workspace
  }

  private func request(_ text: String) throws -> SearchModel.Request {
    SearchModel.Request(text: text, choices: SearchChoices(), today: try #require(CivilDate("2026-03-09")))
  }

  @Test func shouldFindPagesAndForgetThemWithTheWords() async throws {
    let workspace = try await workspace(["Plan", "Plan B", "Notes"])
    let model = SearchModel()
    await model.answer(try request("plan"), in: workspace)
    #expect(model.outcome == .found && model.total == 2 && !model.isWorking)
    #expect(Set(model.hits.map(\.page.title)) == ["Plan", "Plan B"])
    await model.answer(try request(""), in: workspace)
    #expect(model.outcome == .idle && model.hits.isEmpty)
  }

  @Test func shouldWalkTheResultsWithTheArrowKeys() async throws {
    let workspace = try await workspace(["Plan", "Plan B"])
    let model = SearchModel()
    await model.answer(try request("plan"), in: workspace)
    #expect(model.target == nil)
    model.moveSelection(by: 1)
    #expect(model.target?.page == model.hits.first?.id)
    model.moveSelection(by: 1)
    #expect(model.target?.page == model.hits.last?.id)
  }
}
