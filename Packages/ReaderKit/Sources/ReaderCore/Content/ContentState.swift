import ShadowStore
import ShadowSync

struct ContentState: Sendable, Equatable {
  let book: ReaderEntry<BookRecord>?
  let chapters: [ReaderEntry<ChapterRecord>]
  let images: [ReaderEntry<BookImageRecord>]

  var liveChapters: [ReaderEntry<ChapterRecord>] { chapters.filter { !$0.isRemoved } }
  var liveImages: [ReaderEntry<BookImageRecord>] { images.filter { !$0.isRemoved } }

  var blobs: Set<BlobID> {
    Set(chapters.compactMap(\.record.blob) + images.compactMap(\.record.blob))
  }

  static func read<Source: ReaderRecordSource & ~Copyable>(_ novel: NovelID, in source: borrowing Source) throws -> ContentState {
    try read(novel, chapters: ChapterRecord.listing(of: novel, in: source).entries, images: BookImageRecord.listing(of: novel, in: source).entries, in: source)
  }

  static func read<Source: ReaderRecordSource & ~Copyable>(
    _ novel: NovelID, chapters: [ReaderEntry<ChapterRecord>], images: [ReaderEntry<BookImageRecord>], in source: borrowing Source
  ) throws -> ContentState {
    let key = ReaderKey.book(novel)
    switch try BookRecord.read(key: key, in: source) {
    case .absent: return ContentState(book: nil, chapters: chapters, images: images)
    case .readable(let entry): return ContentState(book: entry, chapters: chapters, images: images)
    case .unreadable(let reason): throw ReaderRecordError.unreadable(key.ref, reason)
    }
  }
}

struct BlobIndex: Sendable, Equatable {
  let byDigest: [ContentDigest: [BlobID]]
  let named: [BlobID: Set<NovelID>]

  static func read<Source: ReaderRecordSource & ~Copyable>(_ novel: NovelID, in source: borrowing Source) throws -> (state: ContentState, index: BlobIndex) {
    let chapters = try ChapterRecord.listing(in: source).entries
    let images = try BookImageRecord.listing(in: source).entries
    let state = try ContentState.read(
      novel, chapters: chapters.filter { $0.record.novel == novel }, images: images.filter { $0.record.novel == novel }, in: source)
    return (state, of(chapters: chapters, images: images))
  }

  private static func of(chapters: [ReaderEntry<ChapterRecord>], images: [ReaderEntry<BookImageRecord>]) -> BlobIndex {
    var byDigest = [ContentDigest: Set<BlobID>]()
    var named = [BlobID: Set<NovelID>]()
    let pairs =
      chapters.compactMap { entry in entry.record.blob.map { ($0, entry.record.sha256, entry.record.novel) } }
      + images.compactMap { entry in entry.record.blob.map { ($0, entry.record.sha256, entry.record.novel) } }
    for (blob, digest, novel) in pairs {
      byDigest[digest, default: []].insert(blob)
      named[blob, default: []].insert(novel)
    }
    return BlobIndex(byDigest: byDigest.mapValues { $0.sorted() }, named: named)
  }
}
