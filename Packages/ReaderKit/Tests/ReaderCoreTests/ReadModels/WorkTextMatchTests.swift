import Foundation
import Testing

@testable import ReaderCore

@Suite("Work text match", TestTimeLimit.quick)
struct WorkTextMatchTests {
  @Test func shouldMatchEveryWordInTheTitleOrAuthorFoldingCaseDiacriticsAndWidth() {
    #expect(WorkTextMatch("glass vale").matches(title: "The Glass Stair", author: "Ada Vale"))
    #expect(WorkTextMatch("cafe").matches(title: "Café Noir", author: nil))
    #expect(WorkTextMatch("abc").matches(title: "ＡＢＣ Tales", author: nil))
    #expect(WorkTextMatch(" MOON ").matches(title: "Paper Moons", author: nil))
    #expect(!WorkTextMatch("glass moon").matches(title: "The Glass Stair", author: "Ada Vale"))
    #expect(!WorkTextMatch("vale").matches(title: "The Glass Stair", author: nil))
  }

  @Test func shouldMatchEverythingWithoutWords() {
    #expect(WorkTextMatch("  \n").isEmpty)
    #expect(WorkTextMatch("  ").matches(title: "Anything", author: nil))
  }

  @Test func shouldNarrowAListToItsMatchingWorks() throws {
    let works = [
      WorkRecord(novel: try ReaderStoreFixture.novel("glass"), title: "The Glass Stair", author: "Ada Vale", chapterCount: 1),
      WorkRecord(novel: try ReaderStoreFixture.novel("noir"), title: "Café Noir", chapterCount: 1),
    ]
    let list = LibraryList(
      items: works.map {
        LibraryItem(
          work: $0, status: nil, rating: nil, shelves: [], addedAtMillis: nil, finishedAtMillis: nil, progress: nil, bookFraction: nil, newChapters: nil,
          isOnDevice: false)
      })

    #expect(list.works(matching: WorkTextMatch("ada")).items.map(\.work.title) == ["The Glass Stair"])
    #expect(list.works(matching: WorkTextMatch("")) == list)
  }
}
