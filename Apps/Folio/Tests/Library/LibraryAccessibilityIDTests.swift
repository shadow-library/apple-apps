import FolioCore
import Testing

@testable import Folio

@Suite("Library accessibility ids", TestTimeLimit.quick)
struct LibraryAccessibilityIDTests {
  @Test("should keep every fixed id under the area and distinct")
  func shouldKeepIdsUnderArea() {
    let fixed = LibraryAccessibilityID.fixed
    #expect(fixed.allSatisfy { $0.hasPrefix("folio.library.") && $0.split(separator: ".").count == 4 })
    #expect(Set(fixed).count == fixed.count)
  }

  @Test("should give rows a key of their own")
  func shouldKeyRows() {
    let page = PageID.new()
    #expect(LibraryAccessibilityID.outlinePage(page).hasPrefix("folio.library.sidebar.page.row."))
    #expect(LibraryAccessibilityID.outlinePage(page) != LibraryAccessibilityID.favorite(page))
    #expect(LibraryAccessibilityID.pickerRow(.workspace) == "folio.library.picker.place.row.workspace")
    #expect(LibraryAccessibilityID.icon(.symbol("doc.text", .red)) == LibraryAccessibilityID.icon(.symbol("doc.text", nil)))
    #expect(LibraryAccessibilityID.sidebarPlace(FolioPlace.trash.text) == "folio.library.sidebar.place.row.trash")
  }
}
