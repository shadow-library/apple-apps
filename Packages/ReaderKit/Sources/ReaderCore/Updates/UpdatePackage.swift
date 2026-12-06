import Foundation
import ShadowStore

/// Builds the package an update imports without reading a chapter into memory: downloaded files and the stored cover are staged by URL and copied into
/// the blob store one at a time, and stored chapters and images carry no bytes, so the importer keeps them exactly as they are.
enum UpdatePackage {
  struct Built: Sendable {
    let package: ReadingPackage
    let skipped: Set<ContentDigest>
  }

  static func build(_ blueprint: UpdateBlueprint, files: [ContentDigest: URL], covers: [ContentDigest: URL], planner: UpdatePlanner) throws(UpdateError)
    -> Built
  {
    let manifest = blueprint.update.manifest
    var chapters = [PackageChapter]()
    for planned in blueprint.chapters {
      switch planned {
      case .kept(let record, let listed):
        let title = planner.trimmed(listed.title, .chapterTitle(number: listed.number))
        chapters.append(PackageChapter(keeping: record, number: listed.number, title: title, sourceID: listed.id, words: listed.words))
      case .fetched(let listed):
        let url = try url(of: listed.sha256, in: files)
        chapters.append(
          PackageChapter(
            staging: url, byteCount: try size(of: url), number: listed.number, title: planner.trimmed(listed.title, .chapterTitle(number: listed.number)),
            sourceID: listed.id, sha256: listed.sha256, words: listed.words))
      }
    }
    var images = [PackageImage]()
    var skipped = Set<ContentDigest>()
    for planned in blueprint.images {
      switch planned.source {
      case .kept(let record, let type):
        images.append(PackageImage(keeping: record, role: planned.role, type: type, chapterNumber: planned.chapterNumber, position: planned.position))
      case .local(let record, _):
        let url = try url(of: record.sha256, in: covers)
        guard let type = try sniff(url) else { throw .downloadUnreadable }
        images.append(
          PackageImage(
            staging: url, byteCount: try size(of: url), role: planned.role, name: record.sha256.hex, chapterNumber: planned.chapterNumber, caption: record.caption,
            position: planned.position, type: type, sha256: record.sha256))
      case .fetched(let listed):
        let url = try url(of: listed.sha256, in: files)
        guard let type = try sniff(url) else {
          skipped.insert(listed.sha256)
          continue
        }
        images.append(
          PackageImage(
            staging: url, byteCount: try size(of: url), role: planned.role, name: listed.path.text, chapterNumber: planned.chapterNumber, caption: nil,
            position: planned.position, type: type, sha256: listed.sha256))
      }
    }
    let metadata = blueprint.metadata
    let package = ReadingPackage(
      novel: manifest.id, revision: manifest.revision, title: metadata.title, author: metadata.author, language: metadata.language, tags: metadata.tags,
      contentKind: metadata.contentKind, direction: metadata.direction, publicationStatus: metadata.publicationStatus, plannedChapters: metadata.plannedChapters,
      chapters: chapters, images: images)
    return Built(package: package, skipped: skipped)
  }

  /// Reads only the first bytes, which name the type.
  static func sniff(_ url: URL) throws(UpdateError) -> BookImageType? {
    do {
      let handle = try FileHandle(forReadingFrom: url)
      defer { try? handle.close() }
      return BookImageType(sniffing: try handle.read(upToCount: 16) ?? Data())
    } catch {
      throw .downloadUnreadable
    }
  }

  private static func url(of digest: ContentDigest, in files: [ContentDigest: URL]) throws(UpdateError) -> URL {
    guard let url = files[digest] else { throw .downloadMissing }
    return url
  }

  private static func size(of url: URL) throws(UpdateError) -> Int {
    guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize else { throw .downloadUnreadable }
    return size
  }
}
