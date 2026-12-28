import CryptoKit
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
  /// Kept and staged chapters are built only by the update engine, which never hands out their package or preview, so their empty `markdown` is never read.
  let bytes: PackageBytes

  public init(number: Int, title: String, sourceID: ChapterID?, sha256: ContentDigest, isVerified: Bool, words: Int, markdown: Data) {
    self.number = number
    self.title = title
    self.sourceID = sourceID
    self.sha256 = sha256
    self.isVerified = isVerified
    self.words = words
    self.markdown = markdown
    bytes = .inline
  }

  init(keeping record: ChapterRecord, number: Int, title: String, sourceID: ChapterID?, words: Int) {
    self.init(number: number, title: title, sourceID: sourceID, sha256: record.sha256, words: words, bytes: .kept(byteCount: record.byteCount))
  }

  init(staging file: URL, byteCount: Int, number: Int, title: String, sourceID: ChapterID?, sha256: ContentDigest, words: Int) {
    self.init(number: number, title: title, sourceID: sourceID, sha256: sha256, words: words, bytes: .staged(file, byteCount: byteCount))
  }

  private init(number: Int, title: String, sourceID: ChapterID?, sha256: ContentDigest, words: Int, bytes: PackageBytes) {
    self.number = number
    self.title = title
    self.sourceID = sourceID
    self.sha256 = sha256
    isVerified = true
    self.words = words
    markdown = Data()
    self.bytes = bytes
  }

  var isKept: Bool { bytes.isKept }
  var byteCount: Int { bytes.count ?? markdown.count }
  var payload: BlobPayload { bytes.file.map(BlobPayload.file) ?? .data(markdown) }
}

public struct PackageImage: Sendable, Equatable {
  public let role: BookImageRole
  public let file: String
  /// Other listed paths whose bytes are this image's.
  public let aliases: [String]
  public let chapterNumber: Int?
  public let caption: String?
  public let position: Int
  public let type: BookImageType
  public let sha256: ContentDigest
  public let data: Data
  /// As on ``PackageChapter``: kept and staged images never leave the update engine, so their empty `data` is never read.
  let bytes: PackageBytes

  public init(
    role: BookImageRole, file: String, aliases: [String] = [], chapterNumber: Int? = nil, caption: String? = nil, position: Int, type: BookImageType, sha256: ContentDigest,
    data: Data
  ) {
    self.role = role
    self.file = file
    self.aliases = aliases
    self.chapterNumber = chapterNumber
    self.caption = caption
    self.position = position
    self.type = type
    self.sha256 = sha256
    self.data = data
    bytes = .inline
  }

  init(
    keeping record: BookImageRecord, role: BookImageRole, name: String? = nil, type: BookImageType, chapterNumber: Int?, caption: String?, position: Int
  ) {
    self.init(
      role: role, file: name ?? record.files.first ?? record.sha256.hex, chapterNumber: chapterNumber, caption: caption, position: position, type: type, sha256: record.sha256,
      bytes: .kept(byteCount: record.byteCount))
  }

  init(
    staging file: URL, byteCount: Int, role: BookImageRole, name: String, chapterNumber: Int?, caption: String?, position: Int, type: BookImageType, sha256: ContentDigest
  ) {
    self.init(
      role: role, file: name, chapterNumber: chapterNumber, caption: caption, position: position, type: type, sha256: sha256,
      bytes: .staged(file, byteCount: byteCount))
  }

  private init(
    role: BookImageRole, file: String, chapterNumber: Int?, caption: String?, position: Int, type: BookImageType, sha256: ContentDigest, bytes: PackageBytes
  ) {
    self.role = role
    self.file = file
    aliases = []
    self.chapterNumber = chapterNumber
    self.caption = caption
    self.position = position
    self.type = type
    self.sha256 = sha256
    data = Data()
    self.bytes = bytes
  }

  var isKept: Bool { bytes.isKept }
  var byteCount: Int { bytes.count ?? data.count }
  var payload: BlobPayload { bytes.file.map(BlobPayload.file) ?? .data(data) }
}

/// Where a package item's bytes are: in memory (`inline`, as a file import reads them), left as stored by an update (`kept`, no bytes at all), or in a
/// verified download the importer copies into the blob store without reading it whole (`staged`).
enum PackageBytes: Sendable, Equatable {
  case inline
  case kept(byteCount: Int)
  case staged(URL, byteCount: Int)

  var isKept: Bool {
    guard case .kept = self else { return false }
    return true
  }

  var count: Int? {
    switch self {
    case .inline: nil
    case .kept(let count), .staged(_, let count): count
    }
  }

  var file: URL? {
    guard case .staged(let url, _) = self else { return nil }
    return url
  }
}

enum BlobPayload: Sendable {
  case data(Data)
  case file(URL)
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
  public let gallery: [GalleryEntry]
  public let wiki: String?
  public let warnings: [ImportWarning]

  public init(
    novel: NovelID, revision: String, title: String, author: String? = nil, language: String? = nil, summary: String? = nil, tags: [String] = [],
    contentKind: ReaderChoice<WorkKind> = .known(.text), direction: ReaderChoice<TextDirection>? = nil, publicationStatus: ReaderChoice<PublicationStatus>? = nil,
    plannedChapters: Int? = nil, chapters: [PackageChapter], images: [PackageImage] = [], gallery: [GalleryEntry] = [], wiki: String? = nil,
    warnings: [ImportWarning] = []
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
    self.gallery = gallery
    self.wiki = wiki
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
    guard gallery.count <= limits.images else { throw .invalidPackage("the package lists more reference images than a reading copy may") }
    texts += gallery.flatMap { entry in [(entry.name, .galleryName), (entry.description, .galleryDescription)] + entry.pictures.map { ($0.caption, .caption) } }
    for (text, field) in texts where (text?.count ?? 0) > limits.characters(of: field) { throw .invalidPackage("a text is longer than a library keeps") }
    guard (wiki?.utf8.count ?? 0) <= CatalogLimits.wikiBytes else { throw .invalidPackage("the wiki is larger than a library keeps") }
    var numbers = Set<Int>()
    var ids = Set<ChapterID>()
    for chapter in chapters {
      guard chapter.number >= 0, chapter.words >= 0 else { throw .invalidPackage("chapter \(chapter.number) has a negative number or word count") }
      guard numbers.insert(chapter.number).inserted else { throw .invalidPackage("chapter \(chapter.number) is listed twice") }
      if let id = chapter.sourceID, !ids.insert(id).inserted { throw .invalidPackage("two chapters share an id") }
      if chapter.isKept { continue }
      let markdown = try Self.bytes(of: chapter.bytes, inline: chapter.markdown, limit: limits.chapterBytes, item: "chapter \(chapter.number)")
      guard ContentDigest.of(markdown) == chapter.sha256 else { throw .invalidPackage("chapter \(chapter.number) does not match its checksum") }
      guard String(validating: markdown, as: UTF8.self) != nil else { throw .invalidPackage("chapter \(chapter.number) is not UTF-8 text") }
    }
    var keys = Set<String>()
    for image in images {
      guard keys.insert("\(image.role.rawValue)/\(image.sha256.hex)").inserted else { throw .invalidPackage("an image is listed twice in one role") }
      if image.isKept { continue }
      let data = try Self.bytes(of: image.bytes, inline: image.data, limit: limits.imageBytes, item: "an image")
      guard ContentDigest.of(data) == image.sha256 else { throw .invalidPackage("an image does not match its checksum") }
      guard BookImageType(sniffing: data) == image.type else { throw .invalidPackage("an image is not the type it claims") }
    }
  }
}

extension ReadingPackage {
  /// A staged file is read one at a time, so checking a package holds at most one item's bytes beyond what it carries inline.
  fileprivate static func bytes(of bytes: PackageBytes, inline: Data, limit: Int, item: String) throws(ContentWriteError) -> Data {
    guard case .staged(let url, let count) = bytes else { return inline }
    guard count <= limit else { throw .invalidPackage("\(item) is larger than a library keeps") }
    guard let handle = try? FileHandle(forReadingFrom: url) else { throw .invalidPackage("\(item) cannot be read") }
    defer { try? handle.close() }
    guard let data = try? handle.read(upToCount: count + 1), data.count == count else { throw .invalidPackage("\(item) cannot be read") }
    return data
  }
}

extension ContentDigest {
  /// Read a chunk at a time; nil when the file cannot be read. `read(upToCount:)` answers nil or empty data at the end of the file.
  static func of(fileAt url: URL) -> ContentDigest? {
    guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
    defer { try? handle.close() }
    var hasher = SHA256()
    while true {
      let chunk: Data?
      do {
        chunk = try handle.read(upToCount: 1 << 20)
      } catch {
        return nil
      }
      guard let chunk, !chunk.isEmpty else { break }
      hasher.update(data: chunk)
    }
    return ContentDigest(hasher.finalize().map { String(format: "%02x", $0) }.joined())
  }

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
