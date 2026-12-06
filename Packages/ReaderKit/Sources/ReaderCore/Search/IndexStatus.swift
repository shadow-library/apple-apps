public struct IndexStatus: Sendable, Equatable {
  public let indexedChapters: Int
  public let storedChapters: Int

  public var isComplete: Bool { indexedChapters >= storedChapters }
}

public struct ChapterReference: Hashable, Sendable {
  public let novel: NovelID
  public let chapter: ChapterID
}

public struct IndexingReport: Sendable, Equatable {
  public var indexed = 0
  public var unchanged = 0
  public var pruned = 0
  public var unavailable = [ChapterReference]()
  public var failed = [ChapterReference]()

  mutating func absorb(_ other: IndexingReport) {
    indexed += other.indexed
    unchanged += other.unchanged
    pruned += other.pruned
    unavailable += other.unavailable
    failed += other.failed
  }
}
