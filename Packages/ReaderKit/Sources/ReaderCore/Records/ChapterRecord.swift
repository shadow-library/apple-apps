import Foundation
import ShadowSync

public struct ChapterRecord: KeyedReaderRecord, RemovableReaderRecord {
  public static let kind = ReaderKind.chapter

  public let novel: NovelID
  public let chapter: ChapterID
  public var number: Int
  public var title: String
  public var sha256: ContentDigest
  public var words: Int
  public var blob: BlobID?
  public var byteCount: Int
  public var revision: String?

  public init(
    novel: NovelID, chapter: ChapterID, number: Int, title: String, sha256: ContentDigest, words: Int, blob: BlobID? = nil, byteCount: Int, revision: String? = nil
  ) {
    self.novel = novel
    self.chapter = chapter
    self.number = number
    self.title = title
    self.sha256 = sha256
    self.words = words
    self.blob = blob
    self.byteCount = byteCount
    self.revision = revision
  }

  public init(key: ReaderKey, reading reader: ReaderMemberReader<ChapterField>) throws(ReaderUnreadable) {
    guard case .chapter(let novel, let chapter) = key else { throw .identity(key.ref) }
    self.init(
      novel: novel, chapter: chapter, number: try reader.required(.number, within: Counts.natural), title: try reader.required(.title), sha256: try reader.required(.sha256),
      words: try reader.required(.words, within: Counts.natural), blob: try reader.optional(.blob), byteCount: try reader.required(.byteCount, within: Counts.natural),
      revision: try reader.optional(.revision))
  }

  public var key: ReaderKey { .chapter(novel, chapter) }

  public var members: ReaderMembers<ChapterField> {
    var members = ReaderMembers<ChapterField>()
    members.put(.number, number)
    members.put(.title, title)
    members.put(.sha256, sha256)
    members.put(.words, words)
    members.put(.blob, blob)
    members.put(.byteCount, byteCount)
    members.put(.revision, revision)
    return members
  }
}
