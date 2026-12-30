import Foundation
import ReaderCore
import Testing

@testable import Reader

@Suite("Library accessibility ids", TestTimeLimit.quick)
struct LibraryAccessibilityIDTests {
  private static let rowKey = /^[a-z0-9]+(-[a-z0-9]+)*$/

  @Test("should keep a kebab-case key as it is")
  func shouldKeepKebabKey() {
    #expect(RowKey.make("glass-stair") == "glass-stair")
  }

  @Test("should fold any other key and keep it distinct with a digest")
  func shouldFoldOtherKeys() {
    let folded = RowKey.make("Glass Stair")
    let other = RowKey.make("glass stair")

    #expect(folded.wholeMatch(of: Self.rowKey) != nil)
    #expect(folded.hasPrefix("glass-stair-"))
    #expect(folded != other)
    #expect(RowKey.make("霧の階段").wholeMatch(of: Self.rowKey) != nil)
  }

  @Test("should build row ids as screen, element, row and key")
  func shouldBuildRowIDs() throws {
    let novel = try LibraryHarness.novel("Glass Stair 2")
    let ids = [
      LibraryAccessibilityID.gridRow(novel), LibraryAccessibilityID.listRow(novel), LibraryAccessibilityID.options(novel), LibraryAccessibilityID.optionsShelf(UUID()),
      LibraryAccessibilityID.sortOption(.dateAdded),
      LibraryAccessibilityID.layoutOption(.grid), LibraryAccessibilityID.rating(3), LibraryAccessibilityID.shelfChip(UUID()),
      StorageAccessibilityID.novelRow(novel), StorageAccessibilityID.removeRow(novel), ImportAccessibilityID.reviewWarning(0),
    ]

    for id in ids {
      let parts = id.split(separator: ".", omittingEmptySubsequences: false)
      #expect(parts.count == 6, "\(id)")
      #expect(parts[4] == "row", "\(id)")
      #expect(String(parts[5]).wholeMatch(of: Self.rowKey) != nil, "\(id)")
    }
  }

  @Test("should give every fixed id a screen and an element")
  func shouldShapeFixedIDs() {
    let fixed = LibraryAccessibilityID.fixed + ImportAccessibilityID.fixed + StorageAccessibilityID.fixed
    for id in fixed {
      #expect(id.split(separator: ".").count == 4, "\(id)")
    }
  }
}
