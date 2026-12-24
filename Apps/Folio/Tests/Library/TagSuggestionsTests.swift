import FolioCore
import Testing

@testable import Folio

@Suite("Library tag suggestions", TestTimeLimit.quick)
@MainActor
struct TagSuggestionsTests {
  private func bench() async throws -> LibraryBench {
    let bench = try await LibraryBench()
    let writes = TagWrites(bench.workspace)
    for name in ["Work", "Homework", "Travel"] { _ = try await writes.create(name) }
    let travel = try #require(try await bench.tag("Travel"))
    try await writes.add(travel.id, to: [bench.plan, bench.home])
    return bench
  }

  private func names(_ suggestions: TagSuggestions) -> [String] {
    suggestions.rows.map { row in
      switch row {
      case .tag(let tag): tag.name
      case .create(let name): "+\(name)"
      }
    }
  }

  @Test("should begin with the tags most pages have, and take none by itself")
  func shouldOfferCommonTags() async throws {
    let suggestions = TagSuggestions(for: "", in: try await bench().tags(), without: [])
    #expect(suggestions.rows.count == 3)
    #expect(names(suggestions).first == "Travel")
    #expect(suggestions.best == nil)
  }

  @Test("should put the tag of that very name first, without offering another")
  func shouldPreferExactName() async throws {
    let suggestions = TagSuggestions(for: " #work ", in: try await bench().tags(), without: [])
    #expect(names(suggestions) == ["Work", "Homework"])
    #expect(suggestions.best == 0)
  }

  @Test("should take a tag that begins so, but make a new one of what is only a part")
  func shouldTellBeginningFromPart() async throws {
    let list = try await bench().tags()
    let beginning = TagSuggestions(for: "tra", in: list, without: [])
    #expect(names(beginning) == ["Travel", "+tra"])
    #expect(beginning.best == 0)
    let part = TagSuggestions(for: "wor", in: list, without: Set([try #require(list.tag(named: "Work")).id]))
    #expect(names(part) == ["Homework", "+wor"])
    #expect(part.best == 1)
  }

  @Test("should offer nothing for a tag the page already has")
  func shouldLeaveOutUsedTags() async throws {
    let list = try await bench().tags()
    let travel = try #require(list.tag(named: "Travel"))
    #expect(TagSuggestions(for: "travel", in: list, without: [travel.id]).rows.isEmpty)
    #expect(TagSuggestions(for: "", in: list, without: [travel.id]).rows.count == 2)
    #expect(TagSuggestions(for: "x", in: nil, without: []).best == nil)
  }

  @Test("should tell Backspace in an empty field from the end of a word")
  func shouldKnowBackspace() {
    let empty = EmptyFieldText.empty
    #expect(EmptyFieldText.isBackspace("", after: empty))
    #expect(!EmptyFieldText.isBackspace("", after: "a"))
    #expect(!EmptyFieldText.isBackspace(empty, after: empty + "a"))
    #expect(EmptyFieldText.text(in: empty + "tag") == "tag")
    #expect(EmptyFieldText.raw(for: "") == empty)
  }

  @Test("should mark the last tag before Backspace removes it")
  func shouldMarkBeforeRemoving() async throws {
    let bench = try await bench()
    let services = LibraryServices.make(bench.workspace, defaults: try LibraryBench.defaults())
    let model = PageTagsModel(page: bench.plan, services: services, window: FolioWindowModel())
    let watching = Task { await model.observe() }
    defer { watching.cancel() }
    try await LibraryBench.until { model.isLoaded }
    #expect(model.tags.map(\.name) == ["Travel"])
    func backspace() {
      let old = model.raw
      model.raw = ""
      model.rawChanged(from: old)
    }
    backspace()
    #expect(model.isLastMarked)
    #expect(model.raw == EmptyFieldText.empty)
    backspace()
    #expect(!model.isLastMarked)
    try await LibraryBench.until { model.tags.isEmpty }
  }

  @Test("should add a new tag on a comma")
  func shouldAddOnComma() async throws {
    let bench = try await bench()
    let services = LibraryServices.make(bench.workspace, defaults: try LibraryBench.defaults())
    services.library.start()
    defer { services.library.stop() }
    let model = PageTagsModel(page: bench.notes, services: services, window: FolioWindowModel())
    let watching = Task { await model.observe() }
    defer { watching.cancel() }
    try await LibraryBench.until { model.isLoaded && services.library.tags != nil }
    let old = model.raw
    model.raw = old + "Reading,"
    model.rawChanged(from: old)
    #expect(model.text.isEmpty)
    try await LibraryBench.until { model.tags.map(\.name) == ["Reading"] }
  }
}
