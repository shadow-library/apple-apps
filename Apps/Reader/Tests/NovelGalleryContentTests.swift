import Foundation
import ReaderCore
import ShadowStore
import Testing

@testable import Reader

@MainActor
@Suite("Novel gallery content", TestTimeLimit.standard)
struct NovelGalleryContentTests {
  @Test("should group entries by kind and hold back what later chapters bring until asked")
  func shouldHoldBackLaterPictures() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let package = try ReaderUITestRichNovel.package()
    try await harness.add(package)
    let listing = try await harness.content.listing(of: package.novel)

    let unread = NovelGalleryContent(listing: listing, furthest: nil, showsLater: false)
    #expect(unread.sections.map(\.group) == [.characters, .places, .items])
    #expect(unread.sections.flatMap(\.items).map(\.name) == ["Mara", "The Harbor Tower", "The Ember Ledger"])
    #expect(unread.pictures.map(\.caption) == ["The gale over the quay"])
    #expect(unread.laterCount == 2)

    let reached = NovelGalleryContent(listing: listing, furthest: ChapterID("c2"), showsLater: false)
    #expect(reached.laterCount == 0)
    #expect(reached == NovelGalleryContent(listing: listing, furthest: nil, showsLater: true))
    #expect(reached.pictures.count == 2)
  }

  @Test("should be empty only when nothing waits either")
  func shouldBeEmptyWithoutPictures() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let package = try LibraryHarness.package()
    try await harness.add(package)
    #expect(NovelGalleryContent(listing: try await harness.content.listing(of: package.novel), furthest: nil, showsLater: false).isEmpty)
  }
}
