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
        images.append(
          PackageImage(
            keeping: record, role: planned.role, name: planned.listed.file, type: type, chapterNumber: planned.chapterNumber,
            caption: caption(planned.listed, planner) ?? record.caption,
            position: planned.position))
      case .local(let record, _):
        let url = try url(of: record.sha256, in: covers)
        guard let type = try sniff(url) else { throw .downloadUnreadable }
        images.append(
          PackageImage(
            staging: url, byteCount: try size(of: url), role: planned.role, name: planned.listed.file ?? record.sha256.hex, chapterNumber: planned.chapterNumber,
            caption: caption(planned.listed, planner) ?? record.caption,
            position: planned.position, type: type, sha256: record.sha256))
      case .fetched(let listed):
        let url = try url(of: listed.sha256, in: files)
        guard let type = try sniff(url) else {
          skipped.insert(listed.sha256)
          continue
        }
        images.append(
          PackageImage(
            staging: url, byteCount: try size(of: url), role: planned.role, name: listed.file ?? listed.path.text, chapterNumber: planned.chapterNumber,
            caption: caption(listed, planner),
            position: planned.position, type: type, sha256: listed.sha256))
      }
    }
    let metadata = blueprint.metadata
    let package = ReadingPackage(
      novel: manifest.id, revision: manifest.revision, title: metadata.title, author: metadata.author, language: metadata.language, tags: metadata.tags,
      contentKind: metadata.contentKind, direction: metadata.direction, publicationStatus: metadata.publicationStatus, plannedChapters: metadata.plannedChapters,
      chapters: chapters, images: images, gallery: gallery(of: manifest, planner: planner), wiki: try wiki(of: blueprint, in: files))
    return Built(package: package, skipped: skipped)
  }

  /// One this version cannot read is kept all the same: a later version may.
  private static func wiki(of blueprint: UpdateBlueprint, in files: [ContentDigest: URL]) throws(UpdateError) -> String? {
    switch blueprint.wiki {
    case nil: return nil
    case .kept(let text): return text
    case .fetched(let listed):
      guard let data = try? Data(contentsOf: try url(of: listed.sha256, in: files)), let text = String(validating: data, as: UTF8.self) else { throw .downloadUnreadable }
      return text
    }
  }

  private static func caption(_ listed: NovelManifest.Image, _ planner: UpdatePlanner) -> String? {
    listed.caption.map { planner.trimmed($0, .caption) }
  }

  private static func gallery(of manifest: NovelManifest, planner: UpdatePlanner) -> [GalleryEntry] {
    let listed = Dictionary(manifest.images.map { ($0.id, $0) }) { first, _ in first }
    let numbers = Dictionary(manifest.chapters.map { ($0.id, $0.number) }) { first, _ in first }
    return manifest.gallery.prefix(planner.limits.images).compactMap { entry in
      let pictures = entry.images.compactMap { id in listed[id].map { GalleryPicture(sha256: $0.sha256, caption: caption($0, planner)) } }
      guard !pictures.isEmpty else { return nil }
      return GalleryEntry(
        kind: ReaderChoice(rawValue: entry.kind), role: entry.role.map { ReaderChoice(rawValue: $0) }, name: planner.trimmed(entry.name, .galleryName),
        description: entry.description.map { planner.trimmed($0, .galleryDescription) }, firstChapter: entry.firstChapter.flatMap { numbers[$0] }, pictures: pictures)
    }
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
