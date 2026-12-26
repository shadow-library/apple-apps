import Foundation
import ShadowCore
import ShadowReading

public enum NovelFileReader {
  static let projectArchiveFormat = "com.shadow.apps.novelforge.project"
  private static let manifestName = "manifest.json"
  private static let projectName = "project.json"
  private static let zipStart: [UInt8] = [0x50, 0x4B, 0x03, 0x04]
  private static let resourceForks = "__MACOSX/"

  @concurrent
  public static func load(contentsOf url: URL, limits: ImportLimits = .standard) async throws(ReaderImportError) -> ReadingPackage {
    try read(contentsOf: url, limits: limits)
  }

  public static func read(contentsOf url: URL, limits: ImportLimits = .standard) throws(ReaderImportError) -> ReadingPackage {
    let zip: ZipArchive
    do {
      zip = try ZipArchive(contentsOf: url, maximumBytes: limits.archiveBytes, maximumEntries: limits.entries)
    } catch {
      throw refusal(of: error, start: (try? FileHandle(forReadingFrom: url)).flatMap { try? $0.read(upToCount: zipStart.count) })
    }
    return try read(zip, limits: limits)
  }

  public static func read(_ data: Data, limits: ImportLimits = .standard) throws(ReaderImportError) -> ReadingPackage {
    guard data.count <= limits.archiveBytes else { throw .tooLarge(.archive) }
    let zip: ZipArchive
    do {
      zip = try ZipArchive(data, maximumEntries: limits.entries)
    } catch {
      throw refusal(of: error, start: data.prefix(zipStart.count))
    }
    return try read(zip, limits: limits)
  }

  private static func read(_ zip: ZipArchive, limits: ImportLimits) throws(ReaderImportError) -> ReadingPackage {
    try screen(zip, limits: limits)
    guard rootFiles(named: projectName, in: zip).isEmpty else { throw .projectArchiveRefused }
    let manifests = rootFiles(named: manifestName, in: zip)
    guard let entry = manifests.first else { throw .notAReadingCopy }
    guard manifests.count == 1 else { throw .unreadable("the file holds more than one manifest") }
    var assembly = PackageAssembly(zip: zip, folder: String(entry.name.dropLast(manifestName.count)), limits: limits)
    let manifest = try manifest(try assembly.contents(of: entry, maximumBytes: limits.manifestBytes, bound: .manifest))
    return try assembly.package(of: manifest)
  }

  private static func screen(_ zip: ZipArchive, limits: ImportLimits) throws(ReaderImportError) {
    var folded = Set<String>()
    var total = 0
    for entry in zip.entries.values.sorted(by: { $0.name.utf8.lexicographicallyPrecedes($1.name.utf8) }) {
      guard !entry.isSymbolicLink, EntryPath.isSafe(entry.name, allowingDirectory: true) else { throw .unsafeEntry(Untrusted.excerpt(entry.name)) }
      guard folded.insert(entry.name.precomposedStringWithCanonicalMapping.lowercased()).inserted else { throw .unsafeEntry(Untrusted.excerpt(entry.name)) }
      total += entry.size
      guard total <= limits.totalBytes else { throw .tooLarge(.total) }
    }
  }

  private static func rootFiles(named name: String, in zip: ZipArchive) -> [ZipArchive.Entry] {
    zip.entries.values.filter { entry in
      let parts = entry.name.split(separator: "/", omittingEmptySubsequences: false)
      return parts.last.map(String.init) == name && parts.count <= 2 && !entry.isDirectory && !entry.name.hasPrefix(resourceForks)
    }
  }

  private static func manifest(_ data: Data) throws(ReaderImportError) -> ReadingManifest {
    do {
      return try ReadingManifest.decode(from: data)
    } catch {
      switch error {
      case .wrongFormat(let format) where format == projectArchiveFormat: throw .projectArchiveRefused
      case .wrongFormat: throw .notAReadingCopy
      case .newerVersion(let version): throw .newerThanThisApp(version: version)
      case .malformed: throw .unreadable("the manifest does not decode")
      case .invalidVersion(let version): throw .unreadable("manifest version \(version) was never written")
      }
    }
  }

  /// A zip archive keeps its list of files at its end, so one cut short can only be told from any other file by its first bytes.
  private static func refusal(of error: ZipArchiveError, start: Data?) -> ReaderImportError {
    switch error {
    case .tooLarge: .tooLarge(.archive)
    case .unreadable where start.map(Array.init) == zipStart: .unreadable("the archive is cut short")
    case .unreadable: .notAReadingCopy
    case .unsupported(let reason), .damaged(let reason): .unreadable(Untrusted.excerpt(reason))
    }
  }
}

enum EntryPath {
  static func isSafe(_ path: String, allowingDirectory: Bool) -> Bool {
    guard !path.isEmpty, !path.hasPrefix("/"), !path.contains("\\"), !path.unicodeScalars.contains(where: Untrusted.isInvisible) else { return false }
    var parts = path.split(separator: "/", omittingEmptySubsequences: false)
    if allowingDirectory, parts.count > 1, parts.last?.isEmpty == true { parts.removeLast() }
    guard let first = parts.first, !first.contains(":") else { return false }
    return parts.allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
  }
}

enum Untrusted {
  private static let excerptLength = 64

  static func isInvisible(_ scalar: Unicode.Scalar) -> Bool {
    [.control, .format, .lineSeparator, .paragraphSeparator].contains(scalar.properties.generalCategory)
  }

  static func excerpt(_ text: String) -> String {
    let scalars = text.unicodeScalars.prefix(excerptLength).map { isInvisible($0) ? "\u{FFFD}" : $0 }
    var excerpt = String(String.UnicodeScalarView(scalars))
    if text.unicodeScalars.count > excerptLength { excerpt += "…" }
    return excerpt
  }
}

private enum ImageRead {
  case image(BookImageType, ContentDigest, Data)
  case refused(ImportWarning)
}

private struct PackageAssembly {
  let zip: ZipArchive
  let folder: String
  let limits: ImportLimits
  private var inflated = 0
  private var imageReads = [String: ImageRead]()

  init(zip: ZipArchive, folder: String, limits: ImportLimits) {
    self.zip = zip
    self.folder = folder
    self.limits = limits
  }

  mutating func package(of manifest: ReadingManifest) throws(ReaderImportError) -> ReadingPackage {
    guard let novel = NovelID(manifest.novel.id) else { throw .unreadable("the novel’s id is not one a library can hold") }
    guard let title = try text(manifest.novel.title, .title) else { throw .unreadable("the novel has no title") }
    guard !manifest.chapters.isEmpty else { throw .unreadable("the reading copy holds no chapters") }
    let chapters = try chapters(of: manifest)
    var warnings = [ImportWarning]()
    let images = try images(of: manifest, chapters: Set(chapters.map(\.number)), warnings: &warnings)
    let gallery = gallery(of: manifest)
    let unverified = chapters.count { !$0.isVerified }
    if chapters.contains(where: { $0.sourceID == nil }) { warnings.insert(.usesNumberIdentity, at: 0) }
    if unverified > 0 { warnings.append(.unverifiedChapters(count: unverified)) }
    return ReadingPackage(
      novel: novel, revision: revision(of: manifest, chapters: chapters, images: images), title: title, author: try text(manifest.novel.author, .author),
      language: try text(manifest.novel.language, .language), summary: try text(manifest.novel.description, .summary), tags: try tags(of: manifest),
      contentKind: ReaderChoice(rawValue: manifest.novel.effectiveKind.rawValue), direction: manifest.novel.direction.map { ReaderChoice(rawValue: $0.rawValue) },
      publicationStatus: manifest.novel.status.map { ReaderChoice(rawValue: $0.rawValue) }, plannedChapters: manifest.novel.plannedChapters.flatMap { $0 >= 0 ? $0 : nil },
      chapters: chapters, images: images, gallery: gallery, warnings: warnings)
  }

  mutating func contents(of entry: ZipArchive.Entry, maximumBytes: Int, bound: ImportBound) throws(ReaderImportError) -> Data {
    guard entry.size <= maximumBytes else { throw .tooLarge(bound) }
    guard inflated + entry.size <= limits.totalBytes else { throw .tooLarge(.total) }
    do {
      let data = try zip.contents(of: entry, maximumBytes: maximumBytes)
      inflated += data.count
      return data
    } catch {
      switch error {
      case .tooLarge: throw .tooLarge(bound)
      case .unreadable(let reason), .unsupported(let reason), .damaged(let reason): throw .unreadable(Untrusted.excerpt(reason))
      }
    }
  }

  private func entry(_ file: String) throws(ReaderImportError) -> ZipArchive.Entry? {
    guard EntryPath.isSafe(file, allowingDirectory: false) else { throw .unsafeEntry(Untrusted.excerpt(file)) }
    guard let entry = zip.entries[folder + file], !entry.isDirectory else { return nil }
    return entry
  }

  private func text(_ value: String?, _ field: ImportText) throws(ReaderImportError) -> String? {
    guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
    guard trimmed.count <= limits.characters(of: field) else { throw .textTooLong(field) }
    return trimmed
  }

  private mutating func chapters(of manifest: ReadingManifest) throws(ReaderImportError) -> [PackageChapter] {
    var numbers = Set<Int>()
    var ids = Set<ChapterID>()
    var files = Set<String>()
    var chapters = [PackageChapter]()
    for listed in manifest.chapters {
      let number = listed.number
      guard number >= 0, listed.wordCount >= 0 else { throw .unreadable("chapter \(number) has a negative number or word count") }
      guard numbers.insert(number).inserted else { throw .unreadable("chapter \(number) is listed twice") }
      guard files.insert(listed.file).inserted else { throw .unreadable("two chapters name \(Untrusted.excerpt(listed.file))") }
      let title = try text(listed.title, .chapterTitle(number: number)) ?? ""
      let sourceID = try listed.id.map { text throws(ReaderImportError) in
        guard let id = ChapterID(text) else { throw .unreadable("chapter \(number)’s id is not one a library can hold") }
        guard ids.insert(id).inserted else { throw .unreadable("two chapters share the id \(Untrusted.excerpt(text))") }
        return id
      }
      guard let entry = try entry(listed.file) else { throw .missingChapter(number: number) }
      let markdown = try contents(of: entry, maximumBytes: limits.chapterBytes, bound: .chapter(number: number))
      let digest = ContentDigest.of(markdown)
      if let declared = listed.sha256 {
        guard let expected = ContentDigest(declared.lowercased()) else { throw .unreadable("chapter \(number)’s checksum is not a SHA-256") }
        guard expected == digest else { throw .hashMismatch(chapter: number) }
      }
      guard String(validating: markdown, as: UTF8.self) != nil else { throw .unreadable("chapter \(number) is not UTF-8 text") }
      chapters.append(
        PackageChapter(number: number, title: title, sourceID: sourceID, sha256: digest, isVerified: listed.sha256 != nil, words: listed.wordCount, markdown: markdown))
    }
    return chapters
  }

  private mutating func images(of manifest: ReadingManifest, chapters: Set<Int>, warnings: inout [ImportWarning]) throws(ReaderImportError) -> [PackageImage] {
    var listed = [(role: BookImageRole, file: String, chapter: Int?, caption: String?, position: Int)]()
    if let cover = manifest.cover { listed.append((.cover, cover, nil, nil, 0)) }
    let pictures = manifest.characters.flatMap { character in character.images.map { (picture: $0, name: character.name) } }
    for (position, item) in pictures.enumerated() { listed.append((.character, item.picture.file, nil, item.picture.caption ?? item.name, position)) }
    let references = (manifest.references ?? []).flatMap(\.images)
    for (position, picture) in references.enumerated() { listed.append((.reference, picture.file, nil, picture.caption, position)) }
    for (position, scene) in manifest.scenes.enumerated() { listed.append((.scene, scene.file, chapters.contains(scene.chapter) ? scene.chapter : nil, scene.caption, position)) }
    guard listed.count <= limits.images else { throw .tooLarge(.images) }

    var images = [PackageImage]()
    var held = [String: Int]()
    for item in listed {
      let caption = try text(item.caption, .caption)
      guard case .image(let type, let digest, let data) = try read(item.file, warnings: &warnings) else { continue }
      let key = "\(item.role.rawValue)/\(digest.hex)"
      if let index = held[key] {
        let first = images[index]
        guard first.file != item.file, !first.aliases.contains(item.file) else { continue }
        images[index] = PackageImage(
          role: first.role, file: first.file, aliases: first.aliases + [item.file], chapterNumber: first.chapterNumber, caption: first.caption, position: first.position,
          type: type, sha256: digest, data: data)
        continue
      }
      held[key] = images.count
      images.append(
        PackageImage(role: item.role, file: item.file, chapterNumber: item.chapter, caption: caption, position: item.position, type: type, sha256: digest, data: data))
    }
    return images
  }

  private func gallery(of manifest: ReadingManifest) -> [GalleryEntry] {
    let characters = manifest.characters.map { entry(.known(.character), name: $0.name, description: $0.appearance, firstChapter: $0.firstChapter, pictures: $0.images) }
    let references = (manifest.references ?? []).map {
      entry(ReaderChoice(rawValue: $0.kind.rawValue), name: $0.name, description: $0.description, firstChapter: $0.firstChapter, pictures: $0.images)
    }
    return (characters + references).compactMap { $0 }
  }

  /// Cut rather than refused: a package written before these texts were read must still import.
  private func entry(_ kind: ReaderChoice<GalleryKind>, name: String, description: String?, firstChapter: Int?, pictures: [ReadingManifest.Picture]) -> GalleryEntry? {
    let shown = pictures.compactMap { picture -> GalleryPicture? in
      guard case .image(_, let digest, _) = imageReads[picture.file] else { return nil }
      return GalleryPicture(sha256: digest, caption: clipped(picture.caption, .caption))
    }
    guard let name = clipped(name, .galleryName), !shown.isEmpty else { return nil }
    return GalleryEntry(
      kind: kind, name: name, description: clipped(description, .galleryDescription), firstChapter: firstChapter.flatMap { $0 >= 0 ? $0 : nil }, pictures: shown)
  }

  private func clipped(_ value: String?, _ field: ImportText) -> String? {
    guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
    return String(trimmed.prefix(limits.characters(of: field)))
  }

  private mutating func read(_ file: String, warnings: inout [ImportWarning]) throws(ReaderImportError) -> ImageRead {
    if let read = imageReads[file] { return read }
    let read: ImageRead
    if let entry = try entry(file) {
      if entry.size > limits.imageBytes {
        read = .refused(.imageTooLarge(file: Untrusted.excerpt(file)))
      } else {
        let data = try contents(of: entry, maximumBytes: limits.imageBytes, bound: .image)
        read = BookImageType(sniffing: data).map { .image($0, ContentDigest.of(data), data) } ?? .refused(.unsupportedImage(file: Untrusted.excerpt(file)))
      }
    } else {
      read = .refused(.missingImage(file: Untrusted.excerpt(file)))
    }
    if case .refused(let warning) = read { warnings.append(warning) }
    imageReads[file] = read
    return read
  }

  private func revision(of manifest: ReadingManifest, chapters: [PackageChapter], images: [PackageImage]) -> String {
    if let declared = manifest.novel.revision, let canonical = IdentifierText.canonical(declared), canonical.utf8.elementsEqual(declared.utf8) { return declared }
    let digests = Dictionary(uniqueKeysWithValues: chapters.map { ($0.number, $0.sha256.hex) })
    let listed = manifest.chapters.map { chapter in
      ReadingManifest.Chapter(
        number: chapter.number, title: chapter.title, file: chapter.file, summary: chapter.summary, wordCount: chapter.wordCount, id: chapter.id,
        sha256: digests[chapter.number])
    }
    return ReadingHash.revision(
      title: manifest.novel.title, author: manifest.novel.author, language: manifest.novel.language, status: manifest.novel.status,
      description: manifest.novel.description, tags: manifest.novel.tags, chapters: listed, assets: images.map { ReadingAsset(file: $0.file, sha256: $0.sha256.hex) },
      pictures: manifest.pictureTexts)
  }

  private func tags(of manifest: ReadingManifest) throws(ReaderImportError) -> [String] {
    let listed = manifest.novel.tags ?? []
    guard listed.count <= limits.tags else { throw .tooLarge(.tags) }
    var seen = Set<String>()
    var tags = [String]()
    for tag in listed {
      guard let trimmed = try text(tag, .tag), seen.insert(trimmed).inserted else { continue }
      tags.append(trimmed)
    }
    return tags
  }
}
