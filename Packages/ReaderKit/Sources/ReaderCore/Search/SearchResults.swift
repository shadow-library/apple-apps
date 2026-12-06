import Foundation

public enum SearchScope: Sendable, Equatable {
  case all
  case novel(NovelID)
}

public enum SearchMatchKind: String, Sendable, Equatable {
  case title
  case author
  case text
}

public struct WorkMatch: Sendable, Equatable {
  public let kind: SearchMatchKind
  public let snippet: SearchSnippet
}

public struct PassageHit: Sendable, Equatable {
  public let chapter: ChapterID
  public let chapterNumber: Int
  public let chapterTitle: String
  public let paragraphIndex: Int
  public let paragraphHash: ParagraphHash
  public let snippet: SearchSnippet
  public let rank: Double
  public let target: ReadingAnchor

  public var matchKind: SearchMatchKind { .text }
}

public struct SearchGroup: Sendable, Equatable {
  public let novel: NovelID
  public let title: String
  public let author: String?
  public let workMatch: WorkMatch?
  public let passages: [PassageHit]
}

public struct SearchResults: Sendable, Equatable {
  public let query: String
  public let groups: [SearchGroup]
  public let isTruncated: Bool

  public var passageCount: Int { groups.reduce(0) { $0 + $1.passages.count } }
}
