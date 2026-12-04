import ShadowTestSupport
import SwiftUI
import Testing

@testable import NovelForge

@MainActor
@Suite("Library columns", TestTimeLimit.standard)
struct LibraryColumnsTests {
  @Test("should fit the three columns only in a wide landscape window")
  func shouldFitOnlyInAWideLandscapeWindow() {
    #expect(LibraryColumns.fit(CGSize(width: 1210, height: 834)))
    #expect(LibraryColumns.fit(CGSize(width: 1024, height: 768)))
    #expect(!LibraryColumns.fit(CGSize(width: 834, height: 1210)))
    #expect(!LibraryColumns.fit(CGSize(width: 1032, height: 1376)))
    #expect(!LibraryColumns.fit(CGSize(width: 956, height: 440)))
  }

  @Test("should show the library at once when the first selection fits")
  func shouldShowTheLibraryAtOnceWhenItFits() {
    var columns = LibraryColumns()

    #expect(columns.select(from: .doubleColumn, fits: true) == .all)
  }

  @Test("should keep a library hidden by hand hidden through a resize")
  func shouldKeepAHiddenLibraryHidden() {
    var columns = LibraryColumns()
    _ = columns.select(from: .doubleColumn, fits: true)

    #expect(columns.resize(from: .doubleColumn, fits: false) == .doubleColumn)
    #expect(columns.resize(from: .doubleColumn, fits: true) == .doubleColumn)
  }

  @Test("should bring back a shown library that a resize collapsed")
  func shouldBringBackACollapsedLibrary() {
    var columns = LibraryColumns()
    _ = columns.select(from: .doubleColumn, fits: true)

    #expect(columns.resize(from: .all, fits: false) == .doubleColumn)
    #expect(columns.resize(from: .doubleColumn, fits: true) == .all)
    #expect(columns.resize(from: .doubleColumn, fits: false) == .doubleColumn)
    #expect(columns.resize(from: .doubleColumn, fits: true) == .doubleColumn)
  }

  @Test("should show the library once it fits after a first selection that did not")
  func shouldShowTheLibraryOnceItFits() {
    var columns = LibraryColumns()

    #expect(columns.select(from: .doubleColumn, fits: false) == .doubleColumn)
    #expect(columns.resize(from: .doubleColumn, fits: true) == .all)
  }

  @Test("should leave a detail-only layout alone")
  func shouldLeaveADetailOnlyLayoutAlone() {
    var columns = LibraryColumns()

    #expect(columns.select(from: .detailOnly, fits: false) == .detailOnly)
    #expect(columns.resize(from: .detailOnly, fits: true) == .detailOnly)
  }
}
