import ShadowReading
import Testing

@testable import ReaderCore

@Suite("Reading anchor", TestTimeLimit.quick)
struct ReadingAnchorTests {
  private let chapter: ChapterID

  init() throws {
    chapter = try #require(ChapterID("c1"))
  }

  private func document(_ paragraphs: [String]) throws -> ChapterDocument {
    try MarkdownParser().chapter(paragraphs.joined(separator: "\n\n"))
  }

  private func anchor(_ index: Int, in document: ChapterDocument) -> ReadingAnchor {
    ReadingAnchor(chapter: chapter, paragraphIndex: index, in: document)
  }

  @Test func shouldHashEquivalentTextEqually() {
    #expect(ParagraphHash.of("Caf\u{65}\u{301}  au\n lait") == ParagraphHash.of("Caf\u{E9} au lait"))
    #expect(ParagraphHash.of("Hello") != ParagraphHash.of("hello"))
    #expect(ParagraphHash.of("a").hex.count == 16)
  }

  @Test func shouldIndexParagraphLikeBlocksOnly() throws {
    let document = try MarkdownParser().chapter("# T\n\nOne\n\n***\n\n> Q1\n>\n> Q2\n\n- a\n- b\n\n```\ncode\n```\n\nEnd")
    #expect(document.paragraphs.map(\.index) == Array(0..<7))
    #expect(document.paragraphs.map(\.blockIndex) == [0, 1, 3, 3, 4, 4, 6])
  }

  @Test func shouldKeepTheAnchorWhenNothingChanged() throws {
    let document = try document(["a", "b", "c"])
    let anchor = anchor(1, in: document)
    #expect(anchor.relocate(in: document) == Relocation(anchor: anchor, quality: .exact))
  }

  @Test func shouldFollowAParagraphInsertedBefore() throws {
    let old = try document(["a", "b", "c"])
    let new = try document(["new", "a", "b", "c"])
    let result = anchor(1, in: old).relocate(in: new)
    #expect(result.quality == .movedByHash)
    #expect(result.anchor.paragraphIndex == 2)
    #expect(result.anchor.paragraphHash == ParagraphHash.of("b"))
  }

  @Test func shouldFollowAParagraphAfterADeletionAbove() throws {
    let old = try document(["a", "b", "c", "d"])
    let new = try document(["b", "c", "d"])
    let result = anchor(2, in: old).relocate(in: new)
    #expect(result.quality == .movedByHash)
    #expect(result.anchor.paragraphIndex == 1)
  }

  @Test func shouldFollowAReorderedParagraph() throws {
    let old = try document(["a", "b", "c"])
    let new = try document(["c", "a", "b"])
    let result = anchor(2, in: old).relocate(in: new)
    #expect(result.quality == .movedByHash)
    #expect(result.anchor.paragraphIndex == 0)
  }

  @Test func shouldPickTheNearestOfSeveralMatchesAndTheEarlierOnATie() throws {
    let new = try document(["x", "same", "y", "z", "same", "w", "same"])
    let old = try document(["p", "q", "r", "s", "same"])
    #expect(anchor(4, in: old).relocate(in: new).anchor.paragraphIndex == 4)
    let tie = try document(["same", "m", "same"])
    #expect(anchor(4, in: old).relocate(in: tie).anchor.paragraphIndex == 2)
    let middle = ReadingAnchor(chapter: chapter, fraction: .start, paragraphIndex: 1, paragraphHash: ParagraphHash.of("same"))
    #expect(middle.relocate(in: tie).anchor.paragraphIndex == 0)
  }

  @Test func shouldFallBackToTheFractionWhenTheParagraphWasEdited() throws {
    let old = try document(["a", "b", "c", "d"])
    let new = try document(["a", "B edited", "c", "d"])
    let result = anchor(1, in: old).relocate(in: new)
    #expect(result.quality == .approximateByFraction)
    #expect(result.anchor.paragraphIndex == 1)
    #expect(result.anchor.paragraphHash == ParagraphHash.of("B edited"))
    #expect(result.anchor.fraction == anchor(1, in: old).fraction)
  }

  @Test func shouldClampTheFractionFallbackIntoTheNewDocument() throws {
    let old = try document(["a", "b", "c", "d"])
    let new = try document(["x"])
    let late = anchor(3, in: old).relocate(in: new)
    #expect(late.anchor.paragraphIndex == 0)
    let end = ReadingAnchor(chapter: chapter, fraction: .end, paragraphIndex: 3, paragraphHash: ParagraphHash.of("gone"))
    #expect(end.relocate(in: try document(["a", "b"])).anchor.paragraphIndex == 1)
  }

  @Test func shouldRelocateAnAnchorWithoutAHashByFraction() throws {
    let new = try document(["a", "b", "c", "d"])
    let bare = ReadingAnchor(chapter: chapter, fraction: ReadingFraction(clamping: 0.5), paragraphIndex: 9, paragraphHash: nil)
    let result = bare.relocate(in: new)
    #expect(result.quality == .approximateByFraction)
    #expect(result.anchor.paragraphIndex == 2)
  }

  @Test func shouldRelocateIntoAnEmptyChapter() {
    let result = anchor(3, in: .empty).relocate(in: .empty)
    #expect(result.quality == .approximateByFraction)
    #expect(result.anchor.paragraphIndex == 0)
    #expect(result.anchor.paragraphHash == nil)
    #expect(result.anchor.fraction == .start)
  }

  @Test func shouldReachTheEndThresholdAtTheLastParagraph() throws {
    let one = try document(["only"])
    #expect(anchor(0, in: one).fraction == .end)
    let many = try document(["a", "b", "c", "d"])
    #expect(anchor(3, in: many).fraction == .end)
    #expect(anchor(3, in: many).fraction >= ProgressPolicy.standard.endOfChapter)
    #expect(anchor(2, in: many).fraction < ProgressPolicy.standard.endOfChapter)
  }

  @Test func shouldKeepTheScrollFractionWhenTheParagraphStaysInPlaceOrNearby() throws {
    let old = try document(["a", "b", "c", "d"])
    let new = try document(["x", "a", "b", "c", "d"])
    let scrolled = ReadingAnchor(chapter: chapter, fraction: ReadingFraction(clamping: 0.45), paragraphIndex: 1, paragraphHash: ParagraphHash.of("b"))
    #expect(scrolled.relocate(in: old).anchor.fraction.millionths == 450_000)
    let moved = scrolled.relocate(in: new)
    #expect(moved.quality == .movedByHash)
    #expect(moved.anchor.paragraphIndex == 2)
    #expect(moved.anchor.fraction.millionths == 450_000)
    let strayed = ReadingAnchor(chapter: chapter, fraction: ReadingFraction(clamping: 0.1), paragraphIndex: 1, paragraphHash: ParagraphHash.of("b"))
    #expect(strayed.relocate(in: new).anchor.fraction.millionths == 400_000)
    let near = ReadingAnchor(chapter: chapter, fraction: ReadingFraction(clamping: 0.5), paragraphIndex: 0, paragraphHash: ParagraphHash.of("b"))
    #expect(near.relocate(in: old).anchor.fraction.millionths == 250_000)
  }

  @Test func shouldRelocateAnEndAnchorIntoALongerChapter() throws {
    let old = try document(["a", "b"])
    let new = try document(["x", "a", "b", "c"])
    let atEnd = ReadingAnchor(chapter: chapter, fraction: .end, paragraphIndex: 1, paragraphHash: ParagraphHash.of("b"))
    let result = atEnd.relocate(in: new)
    #expect(result.anchor.paragraphIndex == 2)
    #expect(result.anchor.fraction.millionths == 500_000)
    #expect(atEnd.relocate(in: old).quality == .exact)
  }

  @Test func shouldRelocateWithFractionOneAndASingleParagraph() throws {
    let single = try document(["only"])
    let atEnd = ReadingAnchor(chapter: chapter, fraction: .end, paragraphIndex: 5, paragraphHash: ParagraphHash.of("gone"))
    let result = atEnd.relocate(in: single)
    #expect(result.quality == .approximateByFraction)
    #expect(result.anchor.paragraphIndex == 0)
    #expect(result.anchor.paragraphHash == ParagraphHash.of("only"))
    let same = ReadingAnchor(chapter: chapter, fraction: .end, paragraphIndex: 0, paragraphHash: ParagraphHash.of("only"))
    #expect(same.relocate(in: single).quality == .exact)
  }

  @Test func shouldMapFractionsToAndFromDoubles() {
    #expect(ReadingFraction(clamping: 0.25).millionths == 250_000)
    #expect(ReadingFraction(clamping: 2) == .end)
    #expect(ReadingFraction(clamping: -1) == .start)
    #expect(ReadingFraction(clamping: .nan) == .start)
    #expect(ReadingFraction(millionths: 500_000)?.value == 0.5)
  }

  @Test func shouldRoundTripThroughAReadingPosition() throws {
    let document = try document(["a", "b"])
    let anchor = anchor(1, in: document)
    #expect(ReadingAnchor(position: anchor.position) == anchor)
  }
}
