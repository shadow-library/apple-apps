import Foundation

public enum TextDirection: String, CaseIterable, Sendable {
  case ltr
  case rtl
}

public struct BookRecord: KeyedReaderRecord, RemovableReaderRecord {
  public static let kind = ReaderKind.book

  public let novel: NovelID
  public var title: String
  public var author: String?
  public var language: String?
  public var contentKind: ReaderChoice<WorkKind>
  public var direction: ReaderChoice<TextDirection>?
  public var publicationStatus: ReaderChoice<PublicationStatus>?
  public var revision: String?
  public var plannedChapters: Int?
  public var chapters: [ChapterID]
  public var gallery: [GalleryEntry]
  /// The catalog's wiki file as it came, so its digest still says whether a newer one is published.
  public var wiki: String?

  public init(
    novel: NovelID, title: String, author: String? = nil, language: String? = nil, contentKind: ReaderChoice<WorkKind> = .known(.text),
    direction: ReaderChoice<TextDirection>? = nil, publicationStatus: ReaderChoice<PublicationStatus>? = nil, revision: String? = nil, plannedChapters: Int? = nil,
    chapters: [ChapterID], gallery: [GalleryEntry] = [], wiki: String? = nil
  ) {
    self.novel = novel
    self.title = title
    self.author = author
    self.language = language
    self.contentKind = contentKind
    self.direction = direction
    self.publicationStatus = publicationStatus
    self.revision = revision
    self.plannedChapters = plannedChapters
    self.chapters = chapters
    self.gallery = gallery
    self.wiki = wiki
  }

  public init(key: ReaderKey, reading reader: ReaderMemberReader<BookField>) throws(ReaderUnreadable) {
    guard case .book(let novel) = key else { throw .identity(key.ref) }
    let chapters: [ChapterID] = try reader.required(.chapters)
    guard Set(chapters).count == chapters.count else { throw .invalid(field: BookField.chapters.rawValue) }
    self.init(
      novel: novel, title: try reader.required(.title), author: try reader.optional(.author), language: try reader.optional(.language),
      contentKind: try reader.required(.kind), direction: try reader.optional(.direction), publicationStatus: try reader.optional(.publicationStatus),
      revision: try reader.optional(.revision), plannedChapters: try reader.optional(.plannedChapters, within: Counts.natural), chapters: chapters,
      gallery: try reader.optional(.gallery) ?? [], wiki: try reader.optional(.wiki))
  }

  public var key: ReaderKey { .book(novel) }

  public var members: ReaderMembers<BookField> {
    var members = ReaderMembers<BookField>()
    members.put(.title, title)
    members.put(.author, author)
    members.put(.language, language)
    members.put(.kind, contentKind)
    members.put(.direction, direction)
    members.put(.publicationStatus, publicationStatus)
    members.put(.revision, revision)
    members.put(.plannedChapters, plannedChapters)
    members.put(.chapters, chapters)
    members.put(.gallery, gallery.isEmpty ? nil : gallery)
    members.put(.wiki, wiki)
    return members
  }
}
