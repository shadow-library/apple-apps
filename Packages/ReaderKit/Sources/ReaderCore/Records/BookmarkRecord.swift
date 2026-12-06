import Foundation

public struct BookmarkRecord: IdentifiedReaderRecord, RemovableReaderRecord {
  public static let kind = ReaderKind.bookmark

  public let id: UUID
  public let novel: NovelID
  public let chapter: ChapterID
  public let paragraphIndex: Int
  public let paragraphHash: ParagraphHash?
  public var note: String?
  public let createdAtMillis: Int64

  public init(
    id: UUID, novel: NovelID, chapter: ChapterID, paragraphIndex: Int, paragraphHash: ParagraphHash? = nil, note: String? = nil, createdAtMillis: Int64
  ) {
    self.id = id
    self.novel = novel
    self.chapter = chapter
    self.paragraphIndex = paragraphIndex
    self.paragraphHash = paragraphHash
    self.note = note
    self.createdAtMillis = createdAtMillis
  }

  public init(id: UUID, reading reader: ReaderMemberReader<BookmarkField>) throws(ReaderUnreadable) {
    self.init(
      id: id, novel: try reader.required(.work), chapter: try reader.required(.chapterID), paragraphIndex: try reader.required(.paragraphIndex, within: Counts.natural),
      paragraphHash: try reader.optional(.paragraphHash), note: try reader.optional(.note), createdAtMillis: try reader.required(.createdAtMillis))
  }

  public var members: ReaderMembers<BookmarkField> {
    var members = ReaderMembers<BookmarkField>()
    members.put(.work, novel)
    members.put(.chapterID, chapter)
    members.put(.paragraphIndex, paragraphIndex)
    members.put(.paragraphHash, paragraphHash)
    members.put(.note, note)
    members.put(.createdAtMillis, createdAtMillis)
    return members
  }
}
