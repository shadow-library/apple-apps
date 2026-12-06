import Foundation
import ShadowReading
import ShadowSync

enum BlobSource: Sendable, Equatable {
  case kept(BlobID)
  case reused(BlobID)
  case put
  case untouched(BlobID?)

  var isPut: Bool { self == .put }
}

struct ChapterPlan: Sendable, Equatable {
  let index: Int
  let chapter: ChapterID
  let digest: ContentDigest
  let change: ChapterChange
  let existing: ReaderEntry<ChapterRecord>?
  let blob: BlobSource
}

struct ImagePlan: Sendable, Equatable {
  let index: Int
  let digest: ContentDigest
  let existing: ReaderEntry<BookImageRecord>?
  let blob: BlobSource
}

enum CoverThumbPlan: Sendable, Equatable {
  case clear
  case kept(BlobID)
  case put
}

private struct StoredKey: Hashable {
  let id: String?
  let number: Int
  let sha256: String

  init(_ chapter: StoredChapter) {
    id = chapter.id
    number = chapter.number
    sha256 = chapter.sha256
  }
}

public struct ImportPreview: Sendable, Equatable {
  public let novel: NovelID
  public let title: String
  public let author: String?
  public let cover: PackageImage?
  public let revision: String
  public let previousRevision: String?
  public let isUpdate: Bool
  public let isSettled: Bool
  public let newCount: Int
  public let changedCount: Int
  public let removedCount: Int
  public let sameCount: Int
  public let usesNumberIdentity: Bool
  public let bytesToStore: Int
  public let warnings: [ImportWarning]

  let package: ReadingPackage
  let basis: ContentState
  let chapters: [ChapterPlan]
  let noLongerInSource: [ChapterID]
  let images: [ImagePlan]
  let retiredImages: [BookImageRecord]
  let coverThumb: CoverThumbPlan

  public var hasChanges: Bool {
    newCount + changedCount + removedCount > 0 || revision != previousRevision || bytesToStore > 0 || !isSettled
  }

  init(
    package: ReadingPackage, content: ContentState, index: BlobIndex, work: ReaderEntry<WorkRecord>?, held: Set<BlobID>, coverThumbDigest: ContentDigest?
  ) throws(ContentWriteError) {
    let listed = content.listedChapters
    let live = content.orderedLiveChapters
    let stored = live.map { StoredChapter($0.record) }
    let storedIndex = Dictionary(stored.enumerated().map { (StoredKey($1), $0) }) { first, _ in first }
    let byChapter = Dictionary(content.chapters.map { ($0.record.chapter, $0) }) { first, _ in first }
    let incoming = package.chapters.map { IncomingChapter(id: $0.sourceID?.text, number: $0.number, sha256: $0.sha256.hex, bytes: $0.byteCount) }
    let diff = ManifestDiff(incoming: incoming, stored: stored)

    func storedEntry(_ chapter: StoredChapter?) -> ReaderEntry<ChapterRecord>? {
      chapter.flatMap { storedIndex[StoredKey($0)] }.map { live[$0] }
    }

    var plans = [ChapterPlan]()
    var resolved = Set<ChapterID>()
    for (position, change) in diff.chapters.prefix(package.chapters.count).enumerated() {
      let chapter = package.chapters[position]
      let matched = storedEntry(change.stored)
      let id = matched?.record.chapter ?? chapter.sourceID ?? ChapterIdentity.numbered(chapter.number, of: package.novel)
      guard resolved.insert(id).inserted else { throw .chapterIdentityConflict(id) }
      if matched == nil, let found = byChapter[id], !found.isRemoved { throw .chapterIdentityConflict(id) }
      let existing = matched ?? byChapter[id]
      let blob: BlobSource =
        if chapter.isKept {
          try Self.untouched(matched.flatMap { change.change == .same && $0.record.sha256 == chapter.sha256 ? $0 : nil })
        } else if let existing, existing.record.sha256 == chapter.sha256, let current = existing.record.blob, held.contains(current) {
          .kept(current)
        } else {
          Self.reusable(chapter.sha256, index: index, held: held)
        }
      plans.append(ChapterPlan(index: position, chapter: id, digest: chapter.sha256, change: change.change, existing: existing, blob: blob))
    }
    let inSource = Set(listed)
    let removed = diff.chapters.filter { $0.change == .removed }.compactMap { storedEntry($0.stored)?.record.chapter }.filter(inSource.contains)

    let byImage = Dictionary(content.images.map { ($0.record.key, $0) }) { first, _ in first }
    var images = [ImagePlan]()
    var kept = Set<ReaderKey>()
    for (position, image) in package.images.enumerated() {
      let key = ReaderKey.image(package.novel, role: .known(image.role), sha256: image.sha256)
      kept.insert(key)
      let existing = byImage[key]
      let blob: BlobSource =
        if image.isKept {
          try Self.untouched(existing)
        } else if let current = existing?.record.blob, held.contains(current) {
          .kept(current)
        } else {
          Self.reusable(image.sha256, index: index, held: held)
        }
      images.append(ImagePlan(index: position, digest: image.sha256, existing: existing, blob: blob))
    }

    let thumb: CoverThumbPlan
    if package.cover?.isKept == true { throw .invalidPackage("the cover carries no bytes") }
    if let cover = package.cover, cover.byteCount <= ContentImporter.coverThumbBytes {
      if let current = work?.record.coverThumb, coverThumbDigest == cover.sha256 { thumb = .kept(current) } else { thumb = .put }
    } else {
      thumb = .clear
    }

    novel = package.novel
    title = package.title
    author = package.author
    cover = package.cover
    revision = package.revision
    previousRevision = content.book.flatMap { $0.isRemoved ? nil : $0.record.revision } ?? work?.record.revision
    isUpdate = work.map { !$0.isRemoved } ?? false
    isSettled = work.map { !$0.isRemoved && $0.record.revision == package.revision } ?? false
    newCount = diff.newCount
    changedCount = diff.changedCount
    removedCount = removed.count
    sameCount = diff.sameCount
    usesNumberIdentity = diff.usesNumberIdentity
    var pending = [ContentDigest: Int]()
    for plan in plans where plan.blob.isPut { pending[plan.digest] = package.chapters[plan.index].byteCount }
    for plan in images where plan.blob.isPut { pending[plan.digest] = package.images[plan.index].byteCount }
    bytesToStore = pending.values.reduce(0, +) + (thumb == .put ? package.cover?.byteCount ?? 0 : 0)
    warnings = package.warnings
    self.package = package
    basis = content
    chapters = plans
    noLongerInSource = removed
    self.images = images
    retiredImages = content.liveImages.map(\.record).filter { !kept.contains($0.key) }
    coverThumb = thumb
  }

  /// A kept chapter or image names the stored record it stands for; one that no longer matches means the library changed since the update was planned.
  private static func untouched<Record>(_ entry: ReaderEntry<Record>?) throws(ContentWriteError) -> BlobSource where Record: ContentBlobRecord {
    guard let entry, !entry.isRemoved else { throw .previewOutdated }
    return .untouched(entry.record.blob)
  }

  private static func reusable(_ digest: ContentDigest, index: BlobIndex, held: Set<BlobID>) -> BlobSource {
    guard let blob = index.byDigest[digest]?.first(where: held.contains) else { return .put }
    return .reused(blob)
  }
}

protocol ContentBlobRecord: Sendable, Equatable {
  var blob: BlobID? { get }
}

extension ChapterRecord: ContentBlobRecord {}
extension BookImageRecord: ContentBlobRecord {}

extension ContentState {
  var listedChapters: [ChapterID] { book.flatMap { $0.isRemoved ? nil : $0.record.chapters } ?? [] }

  /// The live chapters in the order a diff against them reads: the book's listed order, then the chapters no longer in the source by number.
  var orderedLiveChapters: [ReaderEntry<ChapterRecord>] {
    let order = Dictionary(listedChapters.enumerated().map { ($1, $0) }) { first, _ in first }
    return liveChapters.sorted { first, second in
      switch (order[first.record.chapter], order[second.record.chapter]) {
      case (let earlier?, let later?): earlier < later
      case (.some, nil): true
      case (nil, .some): false
      case (nil, nil): (first.record.number, first.record.chapter) < (second.record.number, second.record.chapter)
      }
    }
  }
}

extension StoredChapter {
  init(_ record: ChapterRecord) {
    self.init(id: ChapterIdentity.isNumbered(record) ? nil : record.chapter.text, number: record.number, sha256: record.sha256.hex)
  }
}
