import ShadowReading
import Testing

@testable import ReaderCore

@Suite("Progress policy", TestTimeLimit.quick)
struct ProgressPolicyTests {
  private let policy = ProgressPolicy.standard
  private let order = ["c1", "c2", "c3", "c4", "c5"].compactMap { ChapterID($0) }

  private func furthest(_ chapter: Int, _ fraction: Double) -> FurthestPosition {
    FurthestPosition(chapter: order[chapter], fraction: ReadingFraction(clamping: fraction))
  }

  private func position(_ chapter: Int, _ fraction: Double) -> ReadingPosition {
    ReadingPosition(chapter: order[chapter], fraction: ReadingFraction(clamping: fraction), paragraphIndex: 0)
  }

  @Test func shouldRecordOnlyAfterTheDwellThreshold() {
    #expect(!policy.isRecordable(arrivedAt: 10, now: 13.9))
    #expect(policy.isRecordable(arrivedAt: 10, now: 14))
    #expect(policy.isRecordable(arrivedAt: 10, now: 100))
  }

  @Test func shouldNotRecordWhenTheClockWentBackwardsOrIsNotFinite() {
    #expect(!policy.isRecordable(arrivedAt: 10, now: 5))
    #expect(!policy.isRecordable(arrivedAt: .nan, now: 100))
    #expect(!policy.isRecordable(arrivedAt: 0, now: .infinity))
  }

  @Test func shouldHonourACustomDwell() {
    #expect(ProgressPolicy(dwellSeconds: 1).isRecordable(arrivedAt: 0, now: 1))
  }

  @Test func shouldMoveFurthestOnlyForward() {
    let current = furthest(2, 0.5)
    #expect(policy.furthest(current: current, candidate: position(2, 0.7), chapterOrder: order) == furthest(2, 0.7))
    #expect(policy.furthest(current: current, candidate: position(3, 0.1), chapterOrder: order) == furthest(3, 0.1))
    #expect(policy.furthest(current: current, candidate: position(2, 0.3), chapterOrder: order) == current)
    #expect(policy.furthest(current: current, candidate: position(0, 0.9), chapterOrder: order) == current)
    #expect(policy.furthest(current: current, candidate: position(2, 0.5), chapterOrder: order) == current)
  }

  @Test func shouldIgnoreACandidateOutsideTheChapterOrder() throws {
    let stranger = ReadingPosition(chapter: try #require(ChapterID("zzz")), fraction: .end, paragraphIndex: 0)
    #expect(policy.furthest(current: furthest(1, 0.2), candidate: stranger, chapterOrder: order) == furthest(1, 0.2))
  }

  @Test func shouldAdoptACandidateWhenTheCurrentFurthestChapterIsUnknown() throws {
    let removed = FurthestPosition(chapter: try #require(ChapterID("old")), fraction: .end)
    #expect(policy.furthest(current: removed, candidate: position(0, 0.1), chapterOrder: order) == furthest(0, 0.1))
  }

  @Test func shouldPromptOnlyWhenRemoteIsMoreThanOneChapterAhead() {
    #expect(policy.isSignificantlyAhead(remote: furthest(3, 0.1), local: position(1, 0.9), chapterOrder: order))
    #expect(!policy.isSignificantlyAhead(remote: furthest(2, 0.9), local: position(1, 0.0), chapterOrder: order))
    #expect(!policy.isSignificantlyAhead(remote: furthest(1, 0.9), local: position(1, 0.0), chapterOrder: order))
    #expect(!policy.isSignificantlyAhead(remote: furthest(0, 0.9), local: position(4, 0.0), chapterOrder: order))
  }

  @Test func shouldNotPromptWhenAChapterIsUnknownLocally() throws {
    let stranger = FurthestPosition(chapter: try #require(ChapterID("zzz")), fraction: .end)
    #expect(!policy.isSignificantlyAhead(remote: stranger, local: position(0, 0), chapterOrder: order))
    #expect(!policy.isSignificantlyAhead(remote: furthest(4, 1), local: position(0, 0), chapterOrder: []))
  }

  @Test func shouldDetectTheEndOnlyInTheLastChapter() {
    #expect(policy.hasReachedEnd(of: position(4, 0.99), chapterOrder: order))
    #expect(!policy.hasReachedEnd(of: position(4, 0.5), chapterOrder: order))
    #expect(!policy.hasReachedEnd(of: position(3, 1.0), chapterOrder: order))
    #expect(!policy.hasReachedEnd(of: position(0, 1.0), chapterOrder: []))
  }

  @Test func shouldFinishACompletedBookAndOnlyCatchUpOnAnOngoingOne() {
    #expect(policy.bookEnd(status: .completed, reachedEnd: true) == .finished)
    #expect(policy.bookEnd(status: .ongoing, reachedEnd: true) == .caughtUp)
    #expect(policy.bookEnd(status: .hiatus, reachedEnd: true) == .caughtUp)
    #expect(policy.bookEnd(status: .unknown("x"), reachedEnd: true) == .caughtUp)
    #expect(policy.bookEnd(status: .completed, reachedEnd: false) == .notReached)
    #expect(policy.shouldMarkFinished(status: .completed, reachedEnd: true))
    #expect(!policy.shouldMarkFinished(status: .ongoing, reachedEnd: true))
    #expect(!policy.shouldMarkFinished(status: .completed, reachedEnd: false))
  }
}
