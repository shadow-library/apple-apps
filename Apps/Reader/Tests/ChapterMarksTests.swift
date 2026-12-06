import Foundation
import ReaderCore
import Testing

@testable import Reader

@MainActor
@Suite("ChapterMarks", TestTimeLimit.standard)
struct ChapterMarksTests {
  private static let chapters = [
    FixtureChapter(id: "c1", number: 1, title: "Arrival", text: "It rained."), FixtureChapter(id: "c2", number: 2, title: "The Stair", text: "She climbed."),
    FixtureChapter(id: "c3", number: 3, title: "The Landing", text: "Then she stopped."),
  ]

  private func listing(_ harness: LibraryHarness) async throws -> ContentListing {
    let package = try LibraryHarness.package(chapters: Self.chapters)
    try await harness.add(package)
    return try await harness.content.listing(of: package.novel)
  }

  private func progress(current: String, furthest: String, fraction: Double) throws -> MergedProgress? {
    let current = try #require(ChapterID(current))
    let furthest = try #require(ChapterID(furthest))
    let record = ReadingProgressRecord(
      novel: try LibraryHarness.novel("glass-stair"), device: UUID(), position: ReadingPosition(chapter: current, fraction: ReadingFraction(clamping: 0.5), paragraphIndex: 2),
      furthest: FurthestPosition(chapter: furthest, fraction: ReadingFraction(clamping: fraction)), updatedAtMillis: 1, deviceName: "Test")
    return MergedProgress.merge(rows: [record], chapterOrder: Self.chapters.compactMap { ChapterID($0.id) })
  }

  @Test("should mark chapters before the furthest place read and the current one current")
  func shouldMarkReadAndCurrent() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let listing = try await listing(harness)

    let marks = ChapterMarks.marks(for: listing, progress: try progress(current: "c2", furthest: "c2", fraction: 0.5))

    #expect(marks.map(\.state) == [.read, .current, .unread])
  }

  @Test("should count the furthest chapter as read once its end is reached")
  func shouldCountFinishedFurthestChapter() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let listing = try await listing(harness)

    let marks = ChapterMarks.marks(for: listing, progress: try progress(current: "c1", furthest: "c3", fraction: 0.99))

    #expect(marks.map(\.state) == [.current, .read, .read])
  }

  @Test("should leave every chapter unread and unchanged before any reading")
  func shouldStartUnread() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let listing = try await listing(harness)

    let marks = ChapterMarks.marks(for: listing, progress: nil)

    #expect(marks.map(\.state) == [.unread, .unread, .unread])
    #expect(marks.allSatisfy { $0.change == nil })
  }
}
