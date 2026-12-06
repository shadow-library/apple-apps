import Foundation

public protocol ContentPresence: Sendable {
  func novelsOnDevice() async throws -> Set<NovelID>
  func changes() -> AsyncStream<Void>
}

public protocol ChapterOrdering: Sendable {
  func chapterIDs(for novel: NovelID) async throws -> [ChapterID]?
}

extension ContentPresence {
  public func changes() -> AsyncStream<Void> { AsyncStream { _ in } }
}

public struct NoContent: ContentPresence, ChapterOrdering {
  public init() {}

  public func novelsOnDevice() async throws -> Set<NovelID> { [] }

  public func chapterIDs(for novel: NovelID) async throws -> [ChapterID]? { nil }
}
