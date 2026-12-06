import Foundation
import ReaderCore
import ShadowStore
import ShadowSync

struct ReaderFixtureError: Error, CustomStringConvertible {
  let description: String
}

enum ReaderStoreFixture {
  static let device = uuid("0190f3a0-0000-7000-8000-0000000000d1")
  static let otherDevice = uuid("0190f3a0-0000-7000-8000-0000000000d2")
  static let shelf = uuid("0190f3a0-0000-7000-8000-0000000000e1")
  static let source = uuid("0190f3a0-0000-7000-8000-0000000000f1")

  static func uuid(_ text: String) -> UUID {
    guard let id = UUID(uuidString: text) else { preconditionFailure("\(text) is a valid UUID") }
    return id
  }

  static func novel(_ text: String = "salt-and-static-3f1c") throws -> NovelID {
    guard let id = NovelID(text) else { throw ReaderFixtureError(description: "\(text) is not a novel id") }
    return id
  }

  static func chapter(_ text: String) throws -> ChapterID {
    guard let id = ChapterID(text) else { throw ReaderFixtureError(description: "\(text) is not a chapter id") }
    return id
  }

  static func hash(_ seed: Character) throws -> ContentDigest {
    guard let hash = ContentDigest(String(repeating: seed, count: ContentDigest.length)) else { throw ReaderFixtureError(description: "\(seed) is not a hex digit") }
    return hash
  }

  static func paragraph(_ text: String) throws -> ParagraphHash {
    guard let hash = ParagraphHash(text) else { throw ReaderFixtureError(description: "\(text) is not a paragraph hash") }
    return hash
  }

  static func fraction(_ millionths: Int) throws -> ReadingFraction {
    guard let fraction = ReadingFraction(millionths: millionths) else { throw ReaderFixtureError(description: "\(millionths) is not a fraction") }
    return fraction
  }

  static func url(_ text: String) throws -> SourceURL {
    guard let url = SourceURL(text) else { throw ReaderFixtureError(description: "\(text) is not a source URL") }
    return url
  }

  static func blob() throws -> BlobID {
    guard let id = BlobID(String(repeating: "ab", count: 32)) else { throw ReaderFixtureError(description: "the fixture blob id is invalid") }
    return id
  }

  static func fixture(_ path: String) throws -> Data {
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0..<4 { root.deleteLastPathComponent() }
    return try Data(contentsOf: root.appending(path: "Fixtures").appending(path: path))
  }

  static func temporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: "ReaderStoreTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }

  static func work() throws -> WorkRecord {
    WorkRecord(
      novel: try novel(), title: "Salt & Static", author: "Ines Okafor", publicationStatus: .known(.ongoing), revision: "9c1e", chapterCount: 38, plannedChapters: 60,
      tags: ["sci-fi"], coverThumb: try blob(), source: WorkSource(source: source, path: "novels/3f1c/novel.json"), followed: true)
  }

  static func progress(device: UUID = device, chapter: String = "c-9f2a", millionths: Int = 620_000, at millis: Int64 = 1_765_000_000_000) throws -> ReadingProgressRecord {
    ReadingProgressRecord(
      novel: try novel(), device: device,
      position: ReadingPosition(chapter: try self.chapter(chapter), fraction: try fraction(millionths), paragraphIndex: 14, paragraphHash: try paragraph("0a1b2c3d4e5f6071")),
      furthest: FurthestPosition(chapter: try self.chapter(chapter), fraction: try fraction(millionths)), updatedAtMillis: millis, deviceName: "Anna’s iPad")
  }

  static func chapterRecord(_ id: String = "c-9f2a", number: Int = 43) throws -> ChapterRecord {
    ChapterRecord(
      novel: try novel(), chapter: try chapter(id), number: number, title: "The Salt Road", sha256: try hash("a"), words: 2_910, blob: try blob(), byteCount: 17_400,
      revision: "9c1e")
  }
}

extension WorkRecord {
  func with(_ change: (inout WorkRecord) -> Void) -> WorkRecord {
    var copy = self
    change(&copy)
    return copy
  }
}
