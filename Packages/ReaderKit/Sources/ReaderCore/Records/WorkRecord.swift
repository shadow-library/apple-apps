import Foundation
import ShadowCore
import ShadowSync

public enum WorkKind: String, CaseIterable, Sendable {
  case text
  case comic
}

public enum PublicationStatus: String, CaseIterable, Sendable {
  case ongoing
  case completed
  case hiatus
}

public struct WorkSource: Hashable, Sendable, ReaderValue {
  public let source: UUID
  public let path: String?

  public init(source: UUID, path: String? = nil) {
    self.source = source
    self.path = path
  }

  public init?(stored: JSONValue) {
    guard
      let value = ReaderMemberReader<WorkSourceMember>.nested(
        stored, { reader throws(ReaderUnreadable) in WorkSource(source: try reader.required(.source), path: try reader.optional(.path)) })
    else { return nil }
    self = value
  }

  public var stored: JSONValue {
    var members = ReaderMembers<WorkSourceMember>()
    members.put(.source, source)
    members.put(.path, path)
    return members.json
  }
}

public struct WorkRecord: KeyedReaderRecord, RemovableReaderRecord {
  public static let kind = ReaderKind.work

  public let novel: NovelID
  public var title: String
  public var author: String?
  public var contentKind: ReaderChoice<WorkKind>
  public var publicationStatus: ReaderChoice<PublicationStatus>?
  public var revision: String?
  public var chapterCount: Int
  public var plannedChapters: Int?
  public var tags: [String]
  public var coverThumb: BlobID?
  public var source: WorkSource?
  public var followed: Bool

  public init(
    novel: NovelID, title: String, author: String? = nil, contentKind: ReaderChoice<WorkKind> = .known(.text), publicationStatus: ReaderChoice<PublicationStatus>? = nil,
    revision: String? = nil, chapterCount: Int, plannedChapters: Int? = nil, tags: [String] = [], coverThumb: BlobID? = nil, source: WorkSource? = nil,
    followed: Bool = false
  ) {
    self.novel = novel
    self.title = title
    self.author = author
    self.contentKind = contentKind
    self.publicationStatus = publicationStatus
    self.revision = revision
    self.chapterCount = chapterCount
    self.plannedChapters = plannedChapters
    self.tags = tags
    self.coverThumb = coverThumb
    self.source = source
    self.followed = followed
  }

  public init(key: ReaderKey, reading reader: ReaderMemberReader<WorkField>) throws(ReaderUnreadable) {
    guard case .work(let novel) = key else { throw .identity(key.ref) }
    self.init(
      novel: novel, title: try reader.required(.title), author: try reader.optional(.author), contentKind: try reader.required(.kind),
      publicationStatus: try reader.optional(.publicationStatus), revision: try reader.optional(.revision),
      chapterCount: try reader.required(.chapterCount, within: Counts.natural),
      plannedChapters: try reader.optional(.plannedChapters, within: Counts.natural), tags: try reader.required(.tags), coverThumb: try reader.optional(.coverThumb),
      source: try reader.optional(.source), followed: try reader.required(.followed))
  }

  public var key: ReaderKey { .work(novel) }

  public var members: ReaderMembers<WorkField> {
    var members = ReaderMembers<WorkField>()
    members.put(.title, title)
    members.put(.author, author)
    members.put(.kind, contentKind)
    members.put(.publicationStatus, publicationStatus)
    members.put(.revision, revision)
    members.put(.chapterCount, chapterCount)
    members.put(.plannedChapters, plannedChapters)
    members.put(.tags, tags)
    members.put(.coverThumb, coverThumb)
    members.put(.source, source)
    members.put(.followed, followed)
    return members
  }
}
