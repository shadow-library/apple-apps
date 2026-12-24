import FolioCore
import Foundation
import Testing

@testable import Folio

@Suite("Library page places", TestTimeLimit.quick)
@MainActor
struct PickerPlaceTests {
  private func lines(_ places: PickerPlaces, excluding: Set<PageID> = [], in bench: LibraryBench) async throws -> [PageContainer] {
    let open: Set = [bench.work, bench.plan]
    return PickerPlace.lines(of: try await bench.tree(), open: open, places: places, excluding: excluding).map(\.container)
  }

  @Test("should begin with the workspace and offer only what takes the page")
  func shouldOfferWhatTakesThePage() async throws {
    let bench = try await LibraryBench()
    let pages: [PageContainer] = [.workspace, .page(bench.work), .page(bench.plan), .page(bench.notes), .page(bench.ideas), .page(bench.home), .page(bench.archive)]
    #expect(try await lines(.pages, in: bench) == pages)
    #expect(try await lines(.folders, in: bench) == [.workspace, .page(bench.work), .page(bench.archive)])
    #expect(try await lines(.pagesAndDatabases, in: bench).contains(.database(bench.clients)))
  }

  @Test("should leave a page out with everything inside it, and nothing after it")
  func shouldExcludeBranch() async throws {
    let bench = try await LibraryBench()
    let left = try await lines(.pagesAndDatabases, excluding: [bench.plan], in: bench)
    #expect(left == [.workspace, .page(bench.work), .database(bench.clients), .page(bench.home), .page(bench.archive)])
  }

  @Test("should find pages by a few letters, but never in the excluded branch")
  func shouldFindPages() async throws {
    let bench = try await LibraryBench()
    let titles = try await bench.workspace.read { try QuickOpen.load(in: $0) }
    let found = PickerPlace.found(titles.matches(for: "note", limit: 20), places: .pages, excluding: [])
    #expect(found.first?.container == .page(bench.notes))
    #expect(found.first?.path == "Work / Plan")
    #expect(PickerPlace.found(titles.matches(for: "note", limit: 20), places: .pages, excluding: [bench.plan]).isEmpty)
  }

  @Test("should put a new folder in the nearest folder around the chosen place")
  func shouldPlaceFolder() async throws {
    let bench = try await LibraryBench()
    let tree = try await bench.tree()
    #expect(NewPagePlace.place(for: .folder, chosen: .page(bench.notes), in: tree) == .page(bench.work))
    #expect(NewPagePlace.place(for: .folder, chosen: .page(bench.home), in: tree) == .workspace)
    #expect(NewPagePlace.place(for: .folder, chosen: .page(bench.archive), in: tree) == .page(bench.archive))
    #expect(NewPagePlace.place(for: .page, chosen: .page(bench.notes), in: tree) == .page(bench.notes))
  }

  @Test("should set the typed letters off, whatever stands before them")
  func shouldMarkLetters() {
    let text = MatchedText.attributed("🌱 Garden", matches: [3..<6, 40..<50])
    let marked = text.runs.filter { $0.inlinePresentationIntent == .stronglyEmphasized }.map { String(text[$0.range].characters) }
    #expect(marked == ["Gar"])
  }

  @Test("should not say a choice is settled before the list answers what is typed")
  func shouldSettle() async throws {
    let bench = try await LibraryBench()
    let model = PagePickerModel(services: LibraryServices.make(bench.workspace, defaults: try LibraryBench.defaults()))
    #expect(model.isSettled)
    model.query = "note"
    #expect(!model.isSettled)
    await model.search(.pages, excluding: [])
    #expect(model.isSettled)
    #expect(model.found?.first?.container == .page(bench.notes))
    model.query = "zzzz"
    await model.search(.pages, excluding: [])
    #expect(!model.isSettled)
    model.query = " "
    await model.search(.pages, excluding: [])
    #expect(model.isSettled)
    #expect(model.found == nil)
  }
}
