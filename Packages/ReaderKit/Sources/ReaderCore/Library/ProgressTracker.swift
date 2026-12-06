import Foundation

public struct ProgressDebounce: Hashable, Sendable {
  public static let standard = ProgressDebounce()

  public let minimumWriteInterval: TimeInterval

  public init(minimumWriteInterval: TimeInterval = 5) {
    self.minimumWriteInterval = minimumWriteInterval
  }
}

public struct ProgressTracker: Sendable {
  private let policy: ProgressPolicy
  private let debounce: ProgressDebounce
  private var arrival: (chapter: ChapterID, at: TimeInterval)?
  private var lastWriteAt: TimeInterval?
  public private(set) var pending: ReadingPosition?

  public init(policy: ProgressPolicy = .standard, debounce: ProgressDebounce = .standard) {
    self.policy = policy
    self.debounce = debounce
  }

  public mutating func observe(_ position: ReadingPosition, at now: TimeInterval) {
    if arrival?.chapter != position.chapter { arrival = (position.chapter, now) }
    guard let arrival, policy.isRecordable(arrivedAt: arrival.at, now: now) else { return }
    pending = position
  }

  public func isWriteDue(at now: TimeInterval) -> Bool {
    guard pending != nil else { return false }
    guard let lastWriteAt else { return true }
    return now - lastWriteAt >= debounce.minimumWriteInterval
  }

  public mutating func take(at now: TimeInterval?) -> ReadingPosition? {
    defer { pending = nil }
    if let now { lastWriteAt = now }
    return pending
  }

  public mutating func restore(_ position: ReadingPosition) {
    if pending == nil { pending = position }
  }
}
