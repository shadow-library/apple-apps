import CoreGraphics
import Foundation
import ReaderCore
import ShadowReading

nonisolated enum ReaderSheet: String, Identifiable, Sendable {
  case appearance
  case contents
  case bookmarks
  case wiki

  var id: Self { self }
}

nonisolated enum TapAction: Equatable, Sendable {
  case back
  case forward
  case toggleChrome
}

nonisolated enum TapZones {
  /// Thirds of the page: sideways for pages (forward on the left in a right-to-left book), top and bottom for scrolling; the swapped layout trades the two ends.
  static func action(at point: CGPoint, in size: CGSize, layout: TapZoneLayout, isRightToLeft: Bool, isVertical: Bool) -> TapAction {
    guard layout != .off, size.width > 0, size.height > 0 else { return .toggleChrome }
    let length = isVertical ? size.height : size.width
    let along = isVertical ? point.y : point.x
    let third = length / 3
    guard along < third || along > third * 2 else { return .toggleChrome }
    var forwardAtEnd = isVertical || !isRightToLeft
    if layout == .swapped { forwardAtEnd.toggle() }
    return (along > third * 2) == forwardAtEnd ? .forward : .back
  }
}

nonisolated struct ReaderChrome: Equatable, Sendable {
  private(set) var isVisible = false
  var isPinned = false
  var sheet: ReaderSheet?

  var showsControls: Bool { isVisible || isPinned || sheet != nil }

  mutating func handle(_ action: TapAction) -> TapAction? {
    if isVisible, !isPinned {
      isVisible = false
      return nil
    }
    guard action != .toggleChrome else {
      isVisible = true
      return nil
    }
    return action
  }

  mutating func show() { isVisible = true }

  mutating func hide() {
    guard sheet == nil else { return }
    isVisible = false
  }

  mutating func present(_ sheet: ReaderSheet) {
    self.sheet = sheet
    isVisible = true
  }

  mutating func dismissSheet() { sheet = nil }

  mutating func didScroll() {
    guard !isPinned, sheet == nil else { return }
    isVisible = false
  }
}

nonisolated struct ContinuousWindow: Equatable, Sendable {
  static let capacity = 3

  let order: [ChapterID]
  private(set) var chapters: [ChapterID]

  init(order: [ChapterID], around chapter: ChapterID?) {
    self.order = order
    if let chapter, order.contains(chapter) {
      chapters = [chapter]
    } else {
      chapters = order.first.map { [$0] } ?? []
    }
  }

  var canExtendForward: Bool { index(of: chapters.last).map { $0 < order.count - 1 } ?? false }
  var canExtendBackward: Bool { index(of: chapters.first).map { $0 > 0 } ?? false }

  @discardableResult
  mutating func extendForward() -> Bool {
    guard canExtendForward, let last = index(of: chapters.last) else { return false }
    chapters.append(order[last + 1])
    if chapters.count > Self.capacity { chapters.removeFirst() }
    return true
  }

  @discardableResult
  mutating func extendBackward() -> Bool {
    guard canExtendBackward, let first = index(of: chapters.first) else { return false }
    chapters.insert(order[first - 1], at: 0)
    if chapters.count > Self.capacity { chapters.removeLast() }
    return true
  }

  mutating func recenter(on chapter: ChapterID) {
    guard order.contains(chapter) else { return }
    chapters = [chapter]
  }

  private func index(of chapter: ChapterID?) -> Int? {
    chapter.flatMap { order.firstIndex(of: $0) }
  }
}

nonisolated struct ConflictKey: Hashable, Sendable {
  let device: UUID
  let updatedAtMillis: Int64
}

nonisolated struct ConflictPrompt: Identifiable, Equatable, Sendable {
  let key: ConflictKey
  let remote: ReadingAnchor
  let remoteChapterNumber: Int
  let localChapterNumber: Int
  let deviceName: String

  var id: ConflictKey { key }
}

nonisolated enum ConflictDecision {
  static func prompt(
    for conflict: ProgressConflict?, at position: ReadingAnchor?, chapterNumbers: [ChapterID: Int], order: [ChapterID], asks: Bool, quietThroughMillis: Int64?,
    answered: [UUID: ReadingPosition], policy: ProgressPolicy = .standard
  ) -> ConflictPrompt? {
    guard asks, let conflict, let position else { return nil }
    let remote = conflict.remote
    let key = ConflictKey(device: remote.device, updatedAtMillis: remote.updatedAtMillis)
    if let earlier = answered[remote.device], !hasMovedOn(from: earlier, to: remote.position, order: order) { return nil }
    if let quietThroughMillis, remote.updatedAtMillis <= quietThroughMillis { return nil }
    guard let remoteNumber = chapterNumbers[remote.position.chapter], let localNumber = chapterNumbers[position.chapter] else { return nil }
    guard policy.isSignificantlyAhead(remote: remote.position, local: position.position, chapterOrder: order) else { return nil }
    return ConflictPrompt(
      key: key, remote: ReadingAnchor(position: remote.position), remoteChapterNumber: remoteNumber, localChapterNumber: localNumber, deviceName: remote.deviceName)
  }

  /// Once the reader has answered for a device, it is asked again only when that device has read on by more than a chapter since.
  private static func hasMovedOn(from earlier: ReadingPosition, to now: ReadingPosition, order: [ChapterID]) -> Bool {
    guard let before = order.firstIndex(of: earlier.chapter), let after = order.firstIndex(of: now.chapter) else { return false }
    return after - before > 1
  }
}

nonisolated enum FinishPrompt: Identifiable, Equatable, Sendable {
  case finished
  case caughtUp(canFollow: Bool)

  var id: String {
    switch self {
    case .finished: "finished"
    case .caughtUp: "caught-up"
    }
  }
}

nonisolated enum FinishDecision {
  static func prompt(
    at position: ReadingAnchor, order: [ChapterID], publication: PublicationStatus?, status: LibraryStatus?, followed: Bool, hasSource: Bool,
    policy: ProgressPolicy = .standard
  ) -> FinishPrompt? {
    let reachedEnd = policy.hasReachedEnd(of: position.position, chapterOrder: order)
    switch policy.bookEnd(status: readingStatus(publication), reachedEnd: reachedEnd) {
    case .notReached: return nil
    case .finished: return status == .finished ? nil : .finished
    case .caughtUp: return .caughtUp(canFollow: hasSource && !followed)
    }
  }

  private static func readingStatus(_ publication: PublicationStatus?) -> ReadingStatus {
    switch publication {
    case .ongoing: .ongoing
    case .completed: .completed
    case .hiatus: .hiatus
    case nil: .unknown("unspecified")
    }
  }
}

nonisolated struct ScrubberScale: Equatable, Sendable {
  static let tickLimit = 60

  private let starts: [Double]
  private let widths: [Double]

  init(weights: [Int]) {
    let positive = weights.map { Double(max($0, 0)) }
    let total = positive.reduce(0, +)
    let shares = total > 0 ? positive.map { $0 / total } : Array(repeating: 1 / Double(max(weights.count, 1)), count: weights.count)
    var start = 0.0
    var starts = [Double]()
    for share in shares {
      starts.append(start)
      start += share
    }
    self.starts = starts
    widths = shares
  }

  var ticks: [Double] {
    guard starts.count > 1, starts.count <= Self.tickLimit else { return [] }
    return Array(starts.dropFirst())
  }

  func value(chapter index: Int, fraction: Double) -> Double {
    guard starts.indices.contains(index) else { return 0 }
    return min(1, max(0, starts[index] + widths[index] * min(max(fraction, 0), 1)))
  }

  func place(at value: Double) -> (chapter: Int, fraction: Double) {
    let value = min(max(value, 0), 1)
    guard let chapter = starts.indices.last(where: { starts[$0] <= value && widths[$0] > 0 }) else { return (0, 0) }
    return (chapter, min(1, (value - starts[chapter]) / widths[chapter]))
  }
}
