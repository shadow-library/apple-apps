import FolioCore
import Foundation
import Testing

@testable import Folio

@Suite("Library lists", TestTimeLimit.quick)
@MainActor
struct PageSortTests {
  @Test("should sort pages by time either way, and by title as a person would")
  func shouldSort() async throws {
    let bench = try await LibraryBench()
    let writes = PageWrites(bench.workspace)
    for title in ["Page 10", "page 9", "Äpfel"] { _ = try await writes.createPage(PageDraft(title: title), in: .workspace) }
    let pages = try await bench.workspace.read { try RecentPages.edited(limit: 50, in: $0) }
    #expect(PageSort.newest.sorted(pages) == pages)
    #expect(PageSort.oldest.sorted(pages) == pages.reversed())
    let titles = PageSort.title.sorted(pages).map(\.page.title).filter { ["Page 10", "page 9", "Äpfel"].contains($0) }
    #expect(titles == ["Äpfel", "page 9", "Page 10"])
  }

  @Test("should greet by the hour")
  func shouldGreet() {
    #expect(Greeting.text(hour: 5).key == "Good morning")
    #expect(Greeting.text(hour: 12).key == "Good afternoon")
    #expect(Greeting.text(hour: 18).key == "Good evening")
    #expect(Greeting.text(hour: 0).key == "Good evening")
  }

  @Test("should call a page without a title untitled, and one at the top by the workspace")
  func shouldNamePages() {
    #expect(PageWords.title("") == PageWords.untitled)
    #expect(PageWords.path([]) == PageWords.workspace)
    #expect(PageWords.path([PageSummary(id: PageID.new(), title: "Work"), PageSummary(id: PageID.new(), title: "")]) == "Work / \(PageWords.untitled)")
  }
}
