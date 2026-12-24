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
    SearchModel.Request(text: text, choices: SearchChoices(), tags: [], today: try #require(CivilDate("2026-03-09")))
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

  @Test func shouldAskAgainWhenAPageThatWasFoundIsRenamedOrTrashed() async throws {
    let workspace = try await workspace(["Plan", "Plan B", "Notes"])
    let model = SearchModel()
    let request = try request("plan")
    await model.answer(request, in: workspace)
    let (first, last) = (try #require(model.hits.first), try #require(model.hits.last))
    model.moveSelection(by: -1)
    var asked = 0
    let following = Task { await model.followHits(in: workspace) { asked += 1 } }
    defer { following.cancel() }
    // The first change may come before it follows, so it is made until it is seen.
    var name = 0
    try await LibraryBench.until {
      name += 1
      try await PageWrites(workspace).rename(first.id, to: "Plan \(name)")
      try await Task.sleep(for: .milliseconds(20))
      return asked > 0
    }
    asked = 0
    _ = try await PageWrites(workspace).trash([last.id])
    try await LibraryBench.until { asked > 0 }
    await model.answer(request, in: workspace)
    #expect(model.hits.map(\.id) == [first.id] && model.hits.first?.page.title == "Plan \(name)")
    #expect(model.selection == nil, "Return must not open a result that is not in the list")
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

  @Test func shouldNotAddTheNextResultsOfAnEarlierSearch() async throws {
    let workspace = try await workspace((1...60).map { "Plan \($0)" })
    _ = try await PageWrites(workspace).createFolder(titled: "Plan", in: .workspace)
    let model = SearchModel()
    let everything = try request("plan")
    await model.answer(everything, in: workspace)
    #expect(model.hits.count == SearchModel.pageSize && model.next != nil)
    var folders = everything
    folders.choices.toggle(.folder)
    let answering = Task { await model.answer(folders, in: workspace) }
    let loading = Task { await model.loadMore(in: workspace) }
    await answering.value
    await loading.value
    #expect(model.hits.map(\.page.variant.known) == [.folder] && model.total == 1 && model.next == nil)
  }

  @Test func shouldGoOnAfterAnAnswerThatOvertookTheNextResults() async throws {
    let workspace = try await workspace((1...60).map { "Plan \($0)" })
    let model = SearchModel()
    let request = try request("plan")
    await model.answer(request, in: workspace)
    let before = try #require(model.nextPage)
    let answering = Task { await model.answer(request, in: workspace) }
    let loading = Task { await model.loadMore(in: workspace) }
    await answering.value
    await loading.value
    #expect(model.more == .none)
    #expect(model.nextPage != nil && model.nextPage != before, "the end of the list asks again only for another page")
    await model.loadMore(in: workspace)
    #expect(Set(model.hits.map(\.id)).count == 60 && model.hits.count == 60 && model.nextPage == nil)
  }
}
