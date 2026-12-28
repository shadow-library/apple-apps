import CryptoKit
import Foundation
import ShadowNetworking
import ShadowReading
import Synchronization

public struct ReaderUITestChapter: Sendable {
  public let id: String
  public let number: Int
  public let title: String
  public let text: String

  var data: Data { Data(text.utf8) }
  var words: Int { text.split(whereSeparator: \.isWhitespace).count }
}

struct ReaderUITestListing: Sendable {
  let status: ReadingStatus
  let plannedChapters: Int
  let words: Int
  let description: String
}

/// The novels UI tests read, built from literals so a run never touches a file or the network.
public struct ReaderUITestNovel: Sendable {
  public let id: String
  public let title: String
  public let author: String
  public let genres: [NovelGenre]
  public let tags: [String]
  public let revision: String
  public let chapters: [ReaderUITestChapter]
  var listing: ReaderUITestListing?

  var folder: String { "novels/\(id)" }
  var manifestPath: String { "\(folder)/novel.json" }

  public func package() throws(ReaderUITestSeedError) -> ReadingPackage {
    ReadingPackage(
      novel: try ReaderUITestCatalogSite.novelID(id), revision: revision, title: title, author: author, tags: tags,
      chapters: try chapters.map { chapter throws(ReaderUITestSeedError) in
        PackageChapter(
          number: chapter.number, title: chapter.title, sourceID: ChapterID(chapter.id), sha256: try ReaderUITestCatalogSite.digest(chapter.data), isVerified: true,
          words: chapter.words, markdown: chapter.data)
      })
  }

  public func entry() throws(ReaderUITestSeedError) -> ShardEntry {
    ShardEntry(
      id: try ReaderUITestCatalogSite.novelID(id), revision: revision, status: listing?.status, title: title, author: author, language: "en", genres: genres, tags: tags,
      description: listing?.description, chapters: chapters.count, plannedChapters: listing?.plannedChapters, words: listing?.words,
      updatedAtMillis: ReaderUITestCatalogSite.firstChange, novel: try ReaderUITestCatalogSite.path(manifestPath))
  }

  func chapterPath(_ chapter: ReaderUITestChapter) throws(ReaderUITestSeedError) -> CatalogPath {
    try ReaderUITestCatalogSite.path("\(folder)/chapters/\(chapter.id).\(ReaderUITestCatalogSite.hex(chapter.data).prefix(8)).md")
  }

  func manifest() throws(ReaderUITestSeedError) -> NovelManifest {
    NovelManifest(
      id: try ReaderUITestCatalogSite.novelID(id), revision: revision,
      chapters: try chapters.map { chapter throws(ReaderUITestSeedError) in
        NovelManifest.Chapter(
          id: try ReaderUITestCatalogSite.chapterID(chapter.id), number: chapter.number, title: chapter.title, words: chapter.words,
          sha256: try ReaderUITestCatalogSite.digest(chapter.data), bytes: chapter.data.count, path: try chapterPath(chapter))
      })
  }

  func revised(_ revision: String, adding chapter: ReaderUITestChapter) -> ReaderUITestNovel {
    ReaderUITestNovel(id: id, title: title, author: author, genres: genres, tags: tags, revision: revision, chapters: chapters + [chapter], listing: listing)
  }
}

public enum ReaderUITestNovels {
  public static let glassStair = ReaderUITestNovel(
    id: "the-glass-stair", title: "The Glass Stair", author: "Ada Vale", genres: [.mystery], tags: ["mystery"], revision: "rev-1",
    chapters: [
      ReaderUITestChapter(id: "c1", number: 1, title: "Arrival", text: "It rained the night Mara reached the lighthouse, and the stair was already lit."),
      ReaderUITestChapter(id: "c2", number: 2, title: "The Stair", text: "She climbed the glass steps one at a time, counting the lamps below her."),
    ])

  public static let glassStairRevised = glassStair.revised(
    "rev-2", adding: ReaderUITestChapter(id: "c3", number: 3, title: "The Door", text: "At the top the door was open, and someone had left a lantern burning."))

  public static let harborLights = ReaderUITestNovel(
    id: "harbor-lights", title: "Harbor Lights", author: "Theo Marsh", genres: [.adventure], tags: ["adventure"], revision: "rev-1",
    chapters: [
      ReaderUITestChapter(id: "c1", number: 1, title: "Low Tide", text: "The boats lay on their sides in the mud, waiting for the sea to come back."),
      ReaderUITestChapter(id: "c2", number: 2, title: "High Water", text: "By evening the harbor was full again and every mast swung toward the lights."),
    ])

  public static let lanternKeeper = ReaderUITestNovel(
    id: "the-lantern-keeper", title: "The Lantern Keeper", author: "Ada Vale", genres: [.mystery], tags: ["mystery"], revision: "rev-1",
    chapters: [
      ReaderUITestChapter(id: "c1", number: 1, title: "Wick", text: "Every lantern on the pier had a keeper, and Ivo kept the last one."),
      ReaderUITestChapter(id: "c2", number: 2, title: "Flame", text: "When the wind took the flame he relit it with his hands cupped close."),
    ])

  public static let tideArchive = ReaderUITestNovel(
    id: "the-tide-archive", title: "The Last Archivist of the Drowned City (Revised Edition)", author: "Ada Vale", genres: [.fantasy, .adventure, .mystery],
    tags: ["lost civilization", "slow burn", "found family", "calm protagonist", "secret identity", "sea monsters", "libraries"], revision: "rev-1",
    chapters: [
      ReaderUITestChapter(id: "c1", number: 1, title: "Ebb", text: "The tide drew back from the archive steps, and for one hour the city was dry again."),
      ReaderUITestChapter(id: "c2", number: 2, title: "Slack Water", text: "Nothing moved in the reading room but the ink, which had started to run uphill."),
    ],
    listing: ReaderUITestListing(
      status: .ongoing, plannedChapters: 40, words: 128_400,
      description:
        "Twice a day the sea gives the drowned city back, and Wren has one hour to carry out what she can. The archive she is sworn to has no other keeper, no roof and no list of what it holds. Then a book comes up dry, in her own handwriting, dated next spring."
    ))
}

/// The sample catalog, answered in the process at an address no network serves. It has published The Glass Stair's first revision and then its second,
/// so a library that downloaded the first finds an update, and Harbor Lights. The private catalogs hold Harbor Lights alone. The held catalog's one novel
/// never finishes downloading: its last chapter is asked for and never answered.
public final class ReaderUITestCatalogSite: HTTPStreamingTransport, DownloadTransport {
  public static let base = "https://catalog.example.org/reader-uitest/"
  public static let name = "Sample Catalog"
  static let heldBase = "https://catalog.example.org/reader-uitest-held/"
  static let firstChange: Int64 = 1_796_000_000_000
  public static let shared = ReaderUITestCatalogSite()

  private let files: Mutex<[String: Data]>
  private let privateFiles: [String: [String: Data]]
  private let heldFiles: [String: Data]
  private let heldURL: String

  init() {
    do {
      let held = ReaderUITestNovels.tideArchive
      heldFiles = try Self.publish([[held]])
      heldURL = Self.heldBase + (try held.chapterPath(held.chapters[held.chapters.count - 1]).text)
      let (first, revised, harbor) = (ReaderUITestNovels.glassStair, ReaderUITestNovels.glassStairRevised, ReaderUITestNovels.harborLights)
      files = Mutex(try Self.publish([[first, harbor], [revised, harbor]]))
      privateFiles = Dictionary(uniqueKeysWithValues: try ReaderUITestPrivateCatalogs.all.map { ($0.base, try Self.publish([[harbor]], as: $0.name)) })
    } catch {
      fatalError("The UI-test catalog could not be built: \(error)")
    }
  }

  public func stream(_ request: URLRequest) async throws -> HTTPStreamingResponse {
    guard let url = request.url else { throw URLError(.badURL) }
    let (status, body) = try answer(to: request, at: url.absoluteString)
    guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: [:]) else { throw URLError(.badServerResponse) }
    let (stream, continuation) = AsyncThrowingStream<Data, any Error>.makeStream()
    if !body.isEmpty { continuation.yield(body) }
    continuation.finish()
    return HTTPStreamingResponse(response: response, body: stream)
  }

  public func download(_ request: URLRequest) async throws -> HTTPStreamingResponse {
    if request.url?.absoluteString == heldURL { try await Task.sleep(for: .seconds(3600)) }
    return try await stream(request)
  }

  private func answer(to request: URLRequest, at url: String) throws -> (status: Int, body: Data) {
    if url.hasPrefix(Self.base) { return Self.found(files.withLock { $0[String(url.dropFirst(Self.base.count))] }) }
    if url.hasPrefix(Self.heldBase) { return Self.found(heldFiles[String(url.dropFirst(Self.heldBase.count))]) }
    for catalog in ReaderUITestPrivateCatalogs.all {
      guard let path = catalog.path(of: url) else { continue }
      guard catalog.admits(request) else { return (catalog.refusal.status, Data(catalog.refusal.body.utf8)) }
      return Self.found(privateFiles[catalog.base]?[path])
    }
    throw URLError(.cannotFindHost)
  }

  private static func found(_ body: Data?) -> (status: Int, body: Data) { body.map { (200, $0) } ?? (404, Data()) }

  /// Each list is one publish, in order; a novel's change is recorded when its revision first appears.
  static func publish(_ rounds: [[ReaderUITestNovel]], as name: String = ReaderUITestCatalogSite.name) throws(ReaderUITestSeedError) -> [String: Data] {
    var files = [String: Data]()
    var changes = [UpdatesFeed.Change]()
    var published = [String: String]()
    var entries = [ShardEntry]()
    for round in rounds {
      entries = []
      for novel in round {
        for chapter in novel.chapters { files[try novel.chapterPath(chapter).text] = chapter.data }
        files[novel.manifestPath] = try json(try novel.manifest())
        entries.append(try novel.entry())
        guard published[novel.id] != novel.revision else { continue }
        published[novel.id] = novel.revision
        changes.append(UpdatesFeed.Change(id: try novelID(novel.id), revision: novel.revision, chapters: novel.chapters.count, atMillis: firstChange + Int64(changes.count)))
      }
    }
    let shard = try json(entries)
    files["shards/0000.json"] = shard
    files["updates.json"] = try json(UpdatesFeed(changes: changes))
    files["index.json"] = try json(
      CatalogIndex(
        name: name, contact: "catalog@example.org", updatedAtMillis: firstChange + Int64(changes.count), count: entries.count,
        shards: [CatalogIndex.Shard(path: try path("shards/0000.json"), count: entries.count, bytes: shard.count, sha256: try digest(shard))],
        updates: try path("updates.json")))
    return files
  }

  static func json(_ value: some Encodable) throws(ReaderUITestSeedError) -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    do {
      return try encoder.encode(value)
    } catch {
      throw .invalid("a catalog file could not be encoded")
    }
  }

  static func hex(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

  static func digest(_ data: Data) throws(ReaderUITestSeedError) -> ContentDigest {
    guard let digest = ContentDigest(hex(data)) else { throw ReaderUITestSeedError.invalid("a digest is not valid") }
    return digest
  }

  static func path(_ text: String) throws(ReaderUITestSeedError) -> CatalogPath {
    guard let path = CatalogPath(text) else { throw ReaderUITestSeedError.invalid("\(text) is not a catalog path") }
    return path
  }

  static func novelID(_ text: String) throws(ReaderUITestSeedError) -> NovelID {
    guard let novel = NovelID(text) else { throw ReaderUITestSeedError.invalid("\(text) is not a novel id") }
    return novel
  }

  static func chapterID(_ text: String) throws(ReaderUITestSeedError) -> ChapterID {
    guard let chapter = ChapterID(text) else { throw ReaderUITestSeedError.invalid("\(text) is not a chapter id") }
    return chapter
  }
}
