import Foundation
import ShadowReading

public enum CatalogImageRole: Hashable, Sendable {
  case cover
  case character
  case scene
  case reference
  case unknown(String)

  public init(rawValue: String) {
    switch rawValue {
    case "cover": self = .cover
    case "character": self = .character
    case "scene": self = .scene
    case "reference": self = .reference
    default: self = .unknown(rawValue)
    }
  }

  public var rawValue: String {
    switch self {
    case .cover: "cover"
    case .character: "character"
    case .scene: "scene"
    case .reference: "reference"
    case .unknown(let value): value
    }
  }
}

/// `novels/{id}/novel.json`, what a follow or a download reads. Unlike a shard, one chapter this version cannot read refuses the whole manifest: a
/// list missing a chapter would read as that chapter's removal.
public struct NovelManifest: Codable, Equatable, Sendable {
  public struct Bundle: Codable, Equatable, Sendable {
    public let path: CatalogPath
    public let bytes: Int
    public let sha256: ContentDigest

    public init(path: CatalogPath, bytes: Int, sha256: ContentDigest) {
      self.path = path
      self.bytes = bytes
      self.sha256 = sha256
    }

    private enum CodingKeys: String, CodingKey {
      case path, bytes, sha256
    }

    public init(from decoder: any Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      path = try container.decode(CatalogPath.self, forKey: .path)
      bytes = try container.count(.bytes, maximum: CatalogLimits.bundleBytes)
      sha256 = try container.digest(.sha256)
    }

    public func encode(to encoder: any Encoder) throws {
      var container = encoder.container(keyedBy: CodingKeys.self)
      try container.encode(path, forKey: .path)
      try container.encode(bytes, forKey: .bytes)
      try container.encode(sha256.hex, forKey: .sha256)
    }
  }

  public struct Chapter: Codable, Equatable, Sendable {
    public let id: ChapterID
    public let number: Int
    public let title: String
    public let words: Int
    public let sha256: ContentDigest
    public let bytes: Int
    public let path: CatalogPath

    public init(id: ChapterID, number: Int, title: String, words: Int, sha256: ContentDigest, bytes: Int, path: CatalogPath) {
      self.id = id
      self.number = number
      self.title = title
      self.words = words
      self.sha256 = sha256
      self.bytes = bytes
      self.path = path
    }

    private enum CodingKeys: String, CodingKey {
      case id, number, title, words, sha256, bytes, path
    }

    public init(from decoder: any Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      id = try container.chapterID(.id)
      number = try container.count(.number, maximum: CatalogLimits.chapterNumber)
      let title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
      guard title.utf8.count <= CatalogLimits.textBytes else { throw ContractViolation(reason: "a chapter title is longer than \(CatalogLimits.textBytes) bytes") }
      self.title = CatalogText.cleaned(title)
      words = try container.optionalCount(.words, maximum: Int(Int32.max)) ?? 0
      sha256 = try container.digest(.sha256)
      bytes = try container.count(.bytes, maximum: CatalogLimits.chapterBytes)
      path = try container.decode(CatalogPath.self, forKey: .path)
    }

    public func encode(to encoder: any Encoder) throws {
      var container = encoder.container(keyedBy: CodingKeys.self)
      try container.encode(id.text, forKey: .id)
      try container.encode(number, forKey: .number)
      try container.encode(title, forKey: .title)
      try container.encode(words, forKey: .words)
      try container.encode(sha256.hex, forKey: .sha256)
      try container.encode(bytes, forKey: .bytes)
      try container.encode(path, forKey: .path)
    }

    public var file: CatalogFile { CatalogFile(path: path, bytes: bytes, sha256: sha256) }
  }

  public struct Image: Codable, Equatable, Sendable {
    public let id: String
    public let role: CatalogImageRole
    public let chapter: ChapterID?
    public let sha256: ContentDigest
    public let bytes: Int?
    public let path: CatalogPath
    /// The path chapter text names the image by, inside the source's folder.
    public let file: String?
    public let caption: String?

    public init(
      id: String, role: CatalogImageRole, chapter: ChapterID? = nil, sha256: ContentDigest, bytes: Int? = nil, path: CatalogPath, file: String? = nil, caption: String? = nil
    ) {
      self.id = id
      self.role = role
      self.chapter = chapter
      self.sha256 = sha256
      self.bytes = bytes
      self.path = path
      self.file = file
      self.caption = caption
    }

    private enum CodingKeys: String, CodingKey {
      case id, role, chapter, sha256, bytes, path, file, caption
    }

    public init(from decoder: any Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      id = try container.rawValue(.id, maximumBytes: 256)
      role = CatalogImageRole(rawValue: try container.rawValue(.role, maximumBytes: CatalogLimits.tagBytes))
      chapter = try container.optionalChapterID(.chapter)
      sha256 = try container.digest(.sha256)
      bytes = try container.optionalCount(.bytes, maximum: CatalogLimits.imageBytes)
      path = try container.decode(CatalogPath.self, forKey: .path)
      file = try container.optionalRawValue(.file, maximumBytes: CatalogLimits.pathBytes)
      caption = try container.optionalText(.caption, maximumBytes: CatalogLimits.textBytes)
    }

    public func encode(to encoder: any Encoder) throws {
      var container = encoder.container(keyedBy: CodingKeys.self)
      try container.encode(id, forKey: .id)
      try container.encode(role.rawValue, forKey: .role)
      try container.encodeIfPresent(chapter?.text, forKey: .chapter)
      try container.encode(sha256.hex, forKey: .sha256)
      try container.encodeIfPresent(bytes, forKey: .bytes)
      try container.encode(path, forKey: .path)
      try container.encodeIfPresent(file, forKey: .file)
      try container.encodeIfPresent(caption, forKey: .caption)
    }

    public var download: CatalogFile { CatalogFile(path: path, bytes: bytes, sha256: sha256, maximumBytes: CatalogLimits.imageBytes) }
  }

  /// Someone or something the images show, naming them by their ids.
  public struct GalleryEntry: Codable, Equatable, Sendable {
    public let kind: String
    public let role: String?
    public let name: String
    public let description: String?
    public let firstChapter: ChapterID?
    public let images: [String]

    public init(kind: String, role: String? = nil, name: String, description: String? = nil, firstChapter: ChapterID? = nil, images: [String]) {
      self.kind = kind
      self.role = role
      self.name = name
      self.description = description
      self.firstChapter = firstChapter
      self.images = images
    }

    private enum CodingKeys: String, CodingKey {
      case kind, role, name, description, firstChapter, images
    }

    public init(from decoder: any Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      kind = try container.rawValue(.kind, maximumBytes: CatalogLimits.tagBytes)
      role = try container.optionalRawValue(.role, maximumBytes: CatalogLimits.tagBytes)
      guard let name = try container.optionalText(.name, maximumBytes: CatalogLimits.textBytes) else { throw ContractViolation(reason: "a gallery entry has no name") }
      self.name = name
      description = try container.optionalText(.description, maximumBytes: CatalogLimits.descriptionBytes, multiline: true)
      firstChapter = try container.optionalChapterID(.firstChapter)
      images = try container.decode([String].self, forKey: .images)
    }

    public func encode(to encoder: any Encoder) throws {
      var container = encoder.container(keyedBy: CodingKeys.self)
      try container.encode(kind, forKey: .kind)
      try container.encodeIfPresent(role, forKey: .role)
      try container.encode(name, forKey: .name)
      try container.encodeIfPresent(description, forKey: .description)
      try container.encodeIfPresent(firstChapter?.text, forKey: .firstChapter)
      try container.encode(images, forKey: .images)
    }
  }

  public struct Wiki: Codable, Equatable, Sendable {
    public let path: CatalogPath
    public let bytes: Int
    public let sha256: ContentDigest

    public init(path: CatalogPath, bytes: Int, sha256: ContentDigest) {
      self.path = path
      self.bytes = bytes
      self.sha256 = sha256
    }

    private enum CodingKeys: String, CodingKey {
      case path, bytes, sha256
    }

    public init(from decoder: any Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      path = try container.decode(CatalogPath.self, forKey: .path)
      bytes = try container.count(.bytes, maximum: CatalogLimits.wikiBytes)
      sha256 = try container.digest(.sha256)
    }

    public func encode(to encoder: any Encoder) throws {
      var container = encoder.container(keyedBy: CodingKeys.self)
      try container.encode(path, forKey: .path)
      try container.encode(bytes, forKey: .bytes)
      try container.encode(sha256.hex, forKey: .sha256)
    }

    public var file: CatalogFile { CatalogFile(path: path, bytes: bytes, sha256: sha256) }
  }

  public let id: NovelID
  public let revision: String
  public let status: ReadingStatus?
  public let bundle: Bundle?
  public let chapters: [Chapter]
  public let images: [Image]
  public let gallery: [GalleryEntry]
  public let wiki: Wiki?

  public init(
    id: NovelID, revision: String, status: ReadingStatus? = nil, bundle: Bundle? = nil, chapters: [Chapter], images: [Image] = [], gallery: [GalleryEntry] = [],
    wiki: Wiki? = nil
  ) {
    self.id = id
    self.revision = revision
    self.status = status
    self.bundle = bundle
    self.chapters = chapters
    self.images = images
    self.gallery = gallery
    self.wiki = wiki
  }

  private enum CodingKeys: String, CodingKey {
    case id, revision, status, bundle, chapters, images, gallery, wiki
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    id = try container.novelID(.id)
    revision = try container.revision(.revision)
    status = try container.optionalRawValue(.status, maximumBytes: CatalogLimits.tagBytes).map(ReadingStatus.init(rawValue:))
    bundle = try container.decodeIfPresent(Bundle.self, forKey: .bundle)
    chapters = try container.decode([Chapter].self, forKey: .chapters)
    guard chapters.count <= CatalogLimits.chaptersPerNovel else { throw ContractViolation(reason: "it lists more than \(CatalogLimits.chaptersPerNovel) chapters") }
    guard Set(chapters.map(\.id)).count == chapters.count else { throw ContractViolation(reason: "a chapter id is listed twice") }
    images = try container.decodeIfPresent([Image].self, forKey: .images) ?? []
    guard images.count <= CatalogLimits.imagesPerNovel else { throw ContractViolation(reason: "it lists more than \(CatalogLimits.imagesPerNovel) images") }
    gallery = try container.decodeIfPresent([GalleryEntry].self, forKey: .gallery) ?? []
    guard gallery.count <= CatalogLimits.imagesPerNovel, gallery.reduce(0, { $0 + $1.images.count }) <= CatalogLimits.imagesPerNovel else {
      throw ContractViolation(reason: "its gallery names more than \(CatalogLimits.imagesPerNovel) images")
    }
    wiki = try container.decodeIfPresent(Wiki.self, forKey: .wiki)
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(id.text, forKey: .id)
    try container.encode(revision, forKey: .revision)
    try container.encodeIfPresent(status, forKey: .status)
    try container.encodeIfPresent(bundle, forKey: .bundle)
    try container.encode(chapters, forKey: .chapters)
    try container.encode(images, forKey: .images)
    if !gallery.isEmpty { try container.encode(gallery, forKey: .gallery) }
    try container.encodeIfPresent(wiki, forKey: .wiki)
  }

  public static func decode(_ data: Data, expecting novel: NovelID? = nil) throws(CatalogError) -> NovelManifest {
    let document = CatalogDocument.novel(novel?.text ?? "manifest")
    let manifest = try CatalogJSON.decode(NovelManifest.self, from: data, document: document, maximumBytes: CatalogLimits.manifestBytes)
    if let novel, manifest.id != novel { throw .identityMismatch(expected: novel.text, found: manifest.id.text) }
    return manifest
  }
}
