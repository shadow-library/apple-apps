import Foundation
import ShadowReading

public protocol ChapterPlaced {
  var chapter: ChapterID { get }
  var fraction: ReadingFraction { get }
}

extension ReadingPosition: ChapterPlaced {}
extension FurthestPosition: ChapterPlaced {}

public enum BookEnd: Hashable, Sendable {
  case notReached
  case caughtUp
  case finished
}

public struct ProgressPolicy: Hashable, Sendable {
  public static let standard = ProgressPolicy()

  public let dwellSeconds: TimeInterval
  public let endOfChapter: ReadingFraction
  public let significantChapterLead: Int

  public init(dwellSeconds: TimeInterval = 4, endOfChapter: ReadingFraction = ReadingFraction(clamping: 0.98), significantChapterLead: Int = 1) {
    self.dwellSeconds = dwellSeconds
    self.endOfChapter = endOfChapter
    self.significantChapterLead = significantChapterLead
  }

  public func isRecordable(arrivedAt: TimeInterval, now: TimeInterval) -> Bool {
    guard arrivedAt.isFinite, now.isFinite else { return false }
    return now - arrivedAt >= dwellSeconds
  }

  public func furthest(current: FurthestPosition, candidate: some ChapterPlaced, chapterOrder: [ChapterID]) -> FurthestPosition {
    guard let candidateIndex = chapterOrder.firstIndex(of: candidate.chapter) else { return current }
    guard let currentIndex = chapterOrder.firstIndex(of: current.chapter) else { return FurthestPosition(chapter: candidate.chapter, fraction: candidate.fraction) }
    let isAhead = candidateIndex > currentIndex || (candidateIndex == currentIndex && candidate.fraction > current.fraction)
    return isAhead ? FurthestPosition(chapter: candidate.chapter, fraction: candidate.fraction) : current
  }

  public func isSignificantlyAhead(remote: some ChapterPlaced, local: some ChapterPlaced, chapterOrder: [ChapterID]) -> Bool {
    guard let remoteIndex = chapterOrder.firstIndex(of: remote.chapter), let localIndex = chapterOrder.firstIndex(of: local.chapter) else { return false }
    return remoteIndex - localIndex > significantChapterLead
  }

  public func hasReachedEnd(of position: some ChapterPlaced, chapterOrder: [ChapterID]) -> Bool {
    guard let last = chapterOrder.last, position.chapter == last else { return false }
    return position.fraction >= endOfChapter
  }

  public func bookEnd(status: ReadingStatus, reachedEnd: Bool) -> BookEnd {
    guard reachedEnd else { return .notReached }
    return status == .completed ? .finished : .caughtUp
  }

  public func shouldMarkFinished(status: ReadingStatus, reachedEnd: Bool) -> Bool {
    bookEnd(status: status, reachedEnd: reachedEnd) == .finished
  }
}
