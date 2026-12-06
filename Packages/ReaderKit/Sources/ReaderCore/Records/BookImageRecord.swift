import Foundation
import ShadowSync

public enum BookImageRole: String, CaseIterable, Sendable {
  case cover
  case character
  case scene
}

public struct BookImageRecord: KeyedReaderRecord, RemovableReaderRecord {
  public static let kind = ReaderKind.image

  public let novel: NovelID
  public let role: ReaderChoice<BookImageRole>
  public let sha256: ContentDigest
  public var chapter: ChapterID?
  public var blob: BlobID?
  public var contentType: String
  public var byteCount: Int
  public var caption: String?
  public var position: Int

  public init(
    novel: NovelID, role: ReaderChoice<BookImageRole>, sha256: ContentDigest, chapter: ChapterID? = nil, blob: BlobID? = nil, contentType: String, byteCount: Int,
    caption: String? = nil, position: Int = 0
  ) {
    self.novel = novel
    self.role = role
    self.sha256 = sha256
    self.chapter = chapter
    self.blob = blob
    self.contentType = contentType
    self.byteCount = byteCount
    self.caption = caption
    self.position = position
  }

  public init(key: ReaderKey, reading reader: ReaderMemberReader<BookImageField>) throws(ReaderUnreadable) {
    guard case .image(let novel, let role, let sha256) = key else { throw .identity(key.ref) }
    self.init(
      novel: novel, role: role, sha256: sha256, chapter: try reader.optional(.chapterID), blob: try reader.optional(.blob), contentType: try reader.required(.contentType),
      byteCount: try reader.required(.byteCount, within: Counts.natural), caption: try reader.optional(.caption), position: try reader.required(.position))
  }

  public var key: ReaderKey { .image(novel, role: role, sha256: sha256) }

  public var members: ReaderMembers<BookImageField> {
    var members = ReaderMembers<BookImageField>()
    members.put(.chapterID, chapter)
    members.put(.blob, blob)
    members.put(.contentType, contentType)
    members.put(.byteCount, byteCount)
    members.put(.caption, caption)
    members.put(.position, position)
    return members
  }
}
