import Foundation
import ShadowCore
import ShadowReading

public struct PackageChapter: Sendable, Equatable {
  public let number: Int
  public let title: String
  public let sourceID: ChapterID?
  public let sha256: ContentDigest
  public let isVerified: Bool
  public let words: Int
  public let markdown: Data

  public init(number: Int, title: String, sourceID: ChapterID?, sha256: ContentDigest, isVerified: Bool, words: Int, markdown: Data) {
    self.number = number
    self.title = title
    self.sourceID = sourceID
    self.sha256 = sha256
    self.isVerified = isVerified
    self.words = words
    self.markdown = markdown
  }
}

public struct PackageImage: Sendable, Equatable {
  public let role: BookImageRole
  public let file: String
  public let chapterNumber: Int?
  public let caption: String?
  public let position: Int
  public let type: BookImageType
  public let sha256: ContentDigest
  public let data: Data

  public init(role: BookImageRole, file: String, chapterNumber: Int? = nil, caption: String? = nil, position: Int, type: BookImageType, sha256: ContentDigest, data: Data) {
    self.role = role
    self.file = file
    self.chapterNumber = chapterNumber
    self.caption = caption
    self.position = position
    self.type = type
    self.sha256 = sha256
    self.data = data
  }
}

public struct ReadingPackage: Sendable, Equatable {
  public let novel: NovelID
  public let revision: String
  public let title: String
  public let author: String?
  public let language: String?
  public let summary: String?
  public let tags: [String]
  public let contentKind: ReaderChoice<WorkKind>
  public let direction: ReaderChoice<TextDirection>?
  public let publicationStatus: ReaderChoice<PublicationStatus>?
  public let plannedChapters: Int?
  public let chapters: [PackageChapter]
  public let images: [PackageImage]
  public let warnings: [ImportWarning]

  public init(
    novel: NovelID, revision: String, title: String, author: String? = nil, language: String? = nil, summary: String? = nil, tags: [String] = [],
    contentKind: ReaderChoice<WorkKind> = .known(.text), direction: ReaderChoice<TextDirection>? = nil, publicationStatus: ReaderChoice<PublicationStatus>? = nil,
    plannedChapters: Int? = nil, chapters: [PackageChapter], images: [PackageImage] = [], warnings: [ImportWarning] = []
  ) {
    self.novel = novel
    self.revision = revision
    self.title = title
    self.author = author
    self.language = language
    self.summary = summary
    self.tags = tags
    self.contentKind = contentKind
    self.direction = direction
    self.publicationStatus = publicationStatus
    self.plannedChapters = plannedChapters
    self.chapters = chapters.sorted { $0.number < $1.number }
    self.images = images
    self.warnings = warnings
  }

  public var cover: PackageImage? { images.first { $0.role == .cover } }

  /// A package may be built from remote data rather than read from a file, so the importer checks it again.
  func validate(within limits: ImportLimits = .standard) throws(ContentWriteError) {
    guard !chapters.isEmpty else { throw .invalidPackage("the package holds no chapters") }
    guard images.count <= limits.images, tags.count <= limits.tags else { throw .invalidPackage("the package lists more images or tags than a reading copy may") }
    guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw .invalidPackage("the novel has no title") }
    var texts: [(String?, ImportText)] = [(title, .title), (author, .author), (language, .language), (summary, .summary)]
    texts += tags.map { ($0, .tag) } + images.map { ($0.caption, .caption) } + chapters.map { ($0.title, .chapterTitle(number: $0.number)) }
    for (text, field) in texts where (text?.count ?? 0) > limits.characters(of: field) { throw .invalidPackage("a text is longer than a library keeps") }
    var numbers = Set<Int>()
    var ids = Set<ChapterID>()
    for chapter in chapters {
      guard chapter.number >= 0, chapter.words >= 0 else { throw .invalidPackage("chapter \(chapter.number) has a negative number or word count") }
      guard numbers.insert(chapter.number).inserted else { throw .invalidPackage("chapter \(chapter.number) is listed twice") }
      if let id = chapter.sourceID, !ids.insert(id).inserted { throw .invalidPackage("two chapters share an id") }
      guard ContentDigest.of(chapter.markdown) == chapter.sha256 else { throw .invalidPackage("chapter \(chapter.number) does not match its checksum") }
      guard String(validating: chapter.markdown, as: UTF8.self) != nil else { throw .invalidPackage("chapter \(chapter.number) is not UTF-8 text") }
    }
    var keys = Set<String>()
    for image in images {
      guard keys.insert("\(image.role.rawValue)/\(image.sha256.hex)").inserted else { throw .invalidPackage("an image is listed twice in one role") }
      guard ContentDigest.of(image.data) == image.sha256 else { throw .invalidPackage("an image does not match its checksum") }
      guard BookImageType(sniffing: image.data) == image.type else { throw .invalidPackage("an image is not the type it claims") }
    }
  }
}

extension ContentDigest {
  static func of(_ data: Data) -> ContentDigest {
    guard let digest = ContentDigest(ReadingHash.sha256Hex(data)) else { preconditionFailure("a SHA-256 is 64 lower-case hex digits") }
    return digest
  }
}

enum ChapterIdentity {
  private static let numberDomain = "com.shadow.library.readercore.number-chapter"

  static func numbered(_ number: Int, of novel: NovelID) -> ChapterID {
    guard let id = ChapterID(derivedID(numberDomain, "\(novel.text)\u{0}\(number)").uuidString.lowercased()) else { preconditionFailure("a UUID is a chapter id") }
    return id
  }

  static func isNumbered(_ chapter: ChapterRecord) -> Bool {
    chapter.chapter == numbered(chapter.number, of: chapter.novel)
  }
}
