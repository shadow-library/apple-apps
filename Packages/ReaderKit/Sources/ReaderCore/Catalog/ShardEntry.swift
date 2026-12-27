import Foundation
import ShadowCore
import ShadowReading

/// One novel as a shard lists it, which is all browse and search read. A shard file is a JSON array of entries, optionally zipped as its only member;
/// a novel listed twice keeps its first entry.
public struct ShardEntry: Codable, Equatable, Sendable {
  public let id: NovelID
  public let revision: String
  public let status: ReadingStatus?
  public let title: String
  public let author: String?
  public let language: String?
  public let kind: ReadingKind
  public let genres: [NovelGenre]
  public let tags: [String]
  public let description: String?
  public let chapters: Int
  public let plannedChapters: Int?
  public let words: Int?
  public let updatedAtMillis: Int64?
  public let cover: CatalogPath?
  public let novel: CatalogPath

  public init(
    id: NovelID, revision: String, status: ReadingStatus? = nil, title: String, author: String? = nil, language: String? = nil, kind: ReadingKind = .text,
    genres: [NovelGenre] = [], tags: [String] = [], description: String? = nil, chapters: Int, plannedChapters: Int? = nil, words: Int? = nil, updatedAtMillis: Int64? = nil,
    cover: CatalogPath? = nil, novel: CatalogPath
  ) {
    self.id = id
    self.revision = revision
    self.status = status
    self.title = title
    self.author = author
    self.language = language
    self.kind = kind
    self.genres = genres
    self.tags = tags
    self.description = description
    self.chapters = chapters
    self.plannedChapters = plannedChapters
    self.words = words
    self.updatedAtMillis = updatedAtMillis
    self.cover = cover
    self.novel = novel
  }

  private enum CodingKeys: String, CodingKey {
    case id, revision, status, title, author, language, kind, genres, tags, description, chapters, plannedChapters, words, updatedAt, cover, novel
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    id = try container.novelID(.id)
    revision = try container.revision(.revision)
    status = try container.optionalRawValue(.status, maximumBytes: CatalogLimits.tagBytes).map(ReadingStatus.init(rawValue:))
    title = try container.text(.title)
    author = try container.optionalText(.author)
    language = try container.language(.language)
    kind = try container.optionalRawValue(.kind, maximumBytes: CatalogLimits.tagBytes).map(ReadingKind.init(rawValue:)) ?? .text
    genres = try Self.labels(.genres, maximum: CatalogLimits.genres, in: container).compactMap(NovelGenre.init(rawValue:))
    tags = try Self.labels(.tags, maximum: CatalogLimits.tags, in: container)
    description = try container.optionalText(.description, maximumBytes: CatalogLimits.descriptionBytes, multiline: true)
    chapters = try container.count(.chapters, maximum: CatalogLimits.chaptersPerNovel)
    plannedChapters = try container.optionalCount(.plannedChapters, maximum: CatalogLimits.chaptersPerNovel)
    words = try container.optionalCount(.words, maximum: Int(Int32.max))
    updatedAtMillis = try container.optionalInstant(.updatedAt)
    cover = try container.decodeIfPresent(CatalogPath.self, forKey: .cover)
    novel = try container.decode(CatalogPath.self, forKey: .novel)
  }

  private static func labels(_ key: CodingKeys, maximum: Int, in container: KeyedDecodingContainer<CodingKeys>) throws -> [String] {
    let raw = try container.decodeIfPresent([String].self, forKey: key) ?? []
    let labels = raw.map { CatalogText.cleaned($0) }
    guard labels.count <= maximum, zip(raw, labels).allSatisfy({ !$1.isEmpty && $0.utf8.count <= CatalogLimits.tagBytes }) else {
      throw ContractViolation(reason: "\(key.stringValue) has more than \(maximum) entries or an empty or long one")
    }
    return labels
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(id.text, forKey: .id)
    try container.encode(revision, forKey: .revision)
    try container.encodeIfPresent(status, forKey: .status)
    try container.encode(title, forKey: .title)
    try container.encodeIfPresent(author, forKey: .author)
    try container.encodeIfPresent(language, forKey: .language)
    try container.encode(kind, forKey: .kind)
    if !genres.isEmpty { try container.encode(genres, forKey: .genres) }
    try container.encode(tags, forKey: .tags)
    try container.encodeIfPresent(description, forKey: .description)
    try container.encode(chapters, forKey: .chapters)
    try container.encodeIfPresent(plannedChapters, forKey: .plannedChapters)
    try container.encodeIfPresent(words, forKey: .words)
    try container.encodeInstant(updatedAtMillis, forKey: .updatedAt)
    try container.encodeIfPresent(cover, forKey: .cover)
    try container.encode(novel, forKey: .novel)
  }
}

public struct CatalogShard: Equatable, Sendable {
  public let entries: [ShardEntry]
  public let skipped: Int

  public init(entries: [ShardEntry], skipped: Int = 0) {
    self.entries = entries
    self.skipped = skipped
  }

  /// `data` is the file as served; its size and SHA-256 are checked against the index before anything in it is read.
  public static func decode(_ data: Data, as shard: CatalogIndex.Shard) throws(CatalogError) -> CatalogShard {
    let document = CatalogDocument.shard(shard.path.text)
    guard data.count == shard.bytes else { throw .sizeMismatch(document, expected: shard.bytes, received: data.count) }
    guard ReadingHash.sha256Hex(data) == shard.sha256.hex else { throw .hashMismatch(document) }
    let json = shard.path.isZip ? try unzip(data, document: document) : data
    let elements = try CatalogJSON.decode([LenientElement<ShardEntry>].self, from: json, document: document, maximumBytes: CatalogLimits.shardJSONBytes)
    guard elements.count <= CatalogLimits.entriesPerShard else { throw .malformed(document, "it lists more than \(CatalogLimits.entriesPerShard) novels") }
    var seen = Set<NovelID>()
    let entries = elements.compactMap(\.value).filter { seen.insert($0.id).inserted }
    return CatalogShard(entries: entries, skipped: elements.count - entries.count)
  }

  private static func unzip(_ data: Data, document: CatalogDocument) throws(CatalogError) -> Data {
    do {
      let archive = try ZipArchive(data, maximumEntries: 4)
      let files = archive.entries.values.filter { !$0.isDirectory }
      guard files.count == 1, let entry = files.first, !entry.isSymbolicLink, entry.name.lowercased().hasSuffix(".json") else {
        throw CatalogError.malformed(document, "a zipped shard holds one JSON file and nothing else")
      }
      return try archive.contents(of: entry, maximumBytes: CatalogLimits.shardJSONBytes)
    } catch let error as CatalogError {
      throw error
    } catch {
      throw .malformed(document, "the zip cannot be read: \(error)")
    }
  }
}
