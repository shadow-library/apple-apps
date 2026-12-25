import Foundation
import ShadowCore
import ShadowStore
import ShadowSync

public struct ProjectArchiveContents: Sendable {
  public let file: ProjectArchiveFile
  public let novel: UUID
  public let entities: [ImportedEntity]
  public let blobFiles: [BlobID: URL]

  public var records: Int { entities.count }
  public var imageCount: Int { blobFiles.count }
  public var missingImages: Int { file.blobs.count - blobFiles.count }

  public func count(of kind: NovelForgeKind) -> Int {
    entities.count { $0.ref.kind == kind.entityKind && !ProjectArchiveContents.isRemoved($0) }
  }

  /// Chapters with a draft in progress: a draft that holds text and has no final chapter.
  public var draftChapters: Int {
    let finals = Set(entities.filter { $0.ref.kind == NovelForgeKind.finalChapter.entityKind && !Self.isRemoved($0) }.compactMap(Self.chapter))
    return entities.count { entity in
      guard entity.ref.kind == NovelForgeKind.draft.entityKind, !Self.isRemoved(entity), let chapter = Self.chapter(of: entity) else { return false }
      return !finals.contains(chapter) && Self.holdsText(entity)
    }
  }

  private static func chapter(of entity: ImportedEntity) -> Int64? {
    switch entity {
    case .record(_, let fields), .revisioned(_, let fields, _, _): fields[CommonField.naturalKey.rawValue]?.objectValue?["chapter"]?.intValue
    case .appended: nil
    }
  }

  private static func holdsText(_ entity: ImportedEntity) -> Bool {
    guard case .revisioned(_, _, let head, let revisions) = entity, let body = revisions.first(where: { $0.id == head })?.body.objectValue else { return false }
    return !(body[DraftContentMember.body.rawValue]?.stringValue ?? "").allSatisfy(\.isWhitespace)
  }

  private static func isRemoved(_ entity: ImportedEntity) -> Bool {
    switch entity {
    case .record(_, let fields), .revisioned(_, let fields, _, _): fields[CommonField.removed.rawValue] == .bool(true)
    case .appended: false
    }
  }
}

/// Reads an archive as untrusted input: sizes are bounded before anything is inflated, `project.json` is found only at the root or in one folder, blobs only at the
/// path an archive names for their id, symbolic links are refused, and everything is checked before an import writes.
public enum ProjectArchiveReader {
  public static let maximumArchiveBytes = 2 * 1024 * 1024 * 1024
  public static let maximumFileBytes = 256 * 1024 * 1024
  public static let maximumEntries = 60_000

  public static func read(_ archive: URL, extractingInto work: URL) throws(ProjectArchiveError) -> ProjectArchiveContents {
    let zip: ZipArchive
    do {
      zip = try ZipArchive(contentsOf: archive, maximumBytes: maximumArchiveBytes, maximumEntries: maximumEntries)
    } catch {
      throw .zip(error)
    }
    let (manifest, folder) = try locateFile(in: zip)
    let file: ProjectArchiveFile
    do {
      file = try JSONDecoder().decode(ProjectArchiveFile.self, from: try zip.contents(of: manifest, maximumBytes: maximumFileBytes))
    } catch let error as ZipArchiveError {
      throw .zip(error)
    } catch {
      throw .malformed("\(ProjectArchiveFile.fileName) does not decode: \(String(describing: error).prefix(200))")
    }
    try check(file)
    guard let novel = UUID(uuidString: file.novel.id) else { throw .malformed("the archive names no project") }
    let entities = try entities(of: file, novel: novel)
    let blobFiles = try extract(file.blobs, from: zip, folder: folder, into: work)
    return ProjectArchiveContents(file: file, novel: novel, entities: entities, blobFiles: blobFiles)
  }

  private static func check(_ file: ProjectArchiveFile) throws(ProjectArchiveError) {
    guard file.format == ProjectArchiveFile.format else { throw .notAnArchive }
    guard file.version >= 1 else { throw .malformed("version \(file.version) was never written") }
    guard file.version <= ProjectArchiveFile.currentVersion else { throw .newerVersion(file.version) }
    guard file.registryVersion <= NovelForgeSchema.version else { throw .newerRecords(file.registryVersion) }
  }

  private static func entities(of file: ProjectArchiveFile, novel: UUID) throws(ProjectArchiveError) -> [ImportedEntity] {
    var kinds = Set<String>()
    for section in file.kinds {
      guard NovelForgeKind(rawValue: section.kind) != nil else { throw .malformed("kind \(section.kind) is not one a project holds") }
      guard kinds.insert(section.kind).inserted else { throw .malformed("kind \(section.kind) is listed twice") }
    }
    let entities: [ImportedEntity]
    do {
      entities = try EntityArchive.entities(of: file.kinds, registry: NovelForgeSchema.registry)
    } catch {
      throw .entity(error)
    }
    var refs = Set<EntityRef>()
    for entity in entities {
      guard refs.insert(entity.ref).inserted else { throw .malformed("\(entity.ref.kind)/\(entity.ref.key) is listed twice") }
      guard ProjectScope.novel(of: entity) == novel else { throw .malformed("\(entity.ref.kind)/\(entity.ref.key) does not belong to the project") }
      if let refusal = NovelForgeSchema.registry.importRefusal(of: entity) { throw .malformed(refusal) }
    }
    guard refs.contains(NovelForgeKey.novel(novel)) else { throw .malformed("the archive holds no project record") }
    return entities
  }

  private static func locateFile(in zip: ZipArchive) throws(ProjectArchiveError) -> (ZipArchive.Entry, folder: String) {
    let found = zip.entries.values.filter { entry in
      let parts = entry.name.split(separator: "/", omittingEmptySubsequences: false)
      return parts.last.map(String.init) == ProjectArchiveFile.fileName && parts.count <= 2 && !entry.name.hasPrefix("__MACOSX/")
    }
    guard let manifest = found.first else { throw .notAnArchive }
    guard found.count == 1 else { throw .malformed("the archive holds more than one project") }
    guard !manifest.isSymbolicLink, !manifest.isDirectory else { throw .malformed("\(ProjectArchiveFile.fileName) is not a file") }
    return (manifest, String(manifest.name.dropLast(ProjectArchiveFile.fileName.count)))
  }

  private static func extract(_ blobs: [ProjectArchiveFile.Blob], from zip: ZipArchive, folder: String, into work: URL) throws(ProjectArchiveError) -> [BlobID: URL] {
    var files = [BlobID: URL]()
    do {
      try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
    } catch {
      throw .file(error.localizedDescription)
    }
    for blob in blobs {
      guard let id = BlobID(blob.id) else { throw .malformed("a blob names no valid id") }
      guard files[id] == nil else { throw .malformed("blob \(id) is listed twice") }
      guard let path = blob.file else { continue }
      guard path == VaultStore.blobPath(id, contentType: blob.contentType) else { throw .malformed("blob \(id) is not where an archive keeps it") }
      guard (1...NovelImages.maximumBytes).contains(blob.byteCount) else { throw .malformed("blob \(id) is not a size an image can be") }
      guard let entry = zip.entries[folder + path] else { throw .malformed("blob \(id) is missing from the archive") }
      guard !entry.isSymbolicLink, !entry.isDirectory, entry.size == blob.byteCount else { throw .malformed("blob \(id) is not the file the archive records") }
      let url = work.appending(path: id.description, directoryHint: .notDirectory)
      do {
        try zip.contents(of: entry, maximumBytes: NovelImages.maximumBytes).write(to: url, options: [.withoutOverwriting, .completeFileProtectionUntilFirstUserAuthentication])
      } catch let error as ZipArchiveError {
        throw .zip(error)
      } catch {
        throw .file(error.localizedDescription)
      }
      files[id] = url
    }
    return files
  }
}

extension VaultStore {
  public func requireNoProject(_ novel: UUID) async throws(ProjectArchiveError) {
    let state: EntityState?
    do {
      state = try await read { transaction in try transaction.state(of: NovelForgeKey.novel(novel)) }
    } catch {
      throw .store(error)
    }
    guard let state else { return }
    if case .purged = state { throw .novelDeletedHere(novel) }
    throw .novelAlreadyHere(novel)
  }

  public func importProject(_ contents: ProjectArchiveContents) async throws(ProjectArchiveError) {
    try await requireNoProject(contents.novel)

    var staged = [StagedBlob]()
    var vault: VaultBlobs?
    do throws(BlobError) {
      if !contents.blobFiles.isEmpty {
        let opened = try VaultBlobs(store: self, maximumBytes: NovelImages.maximumBytes)
        vault = opened
        for (id, url) in contents.blobFiles.sorted(by: { $0.key < $1.key }) { staged.append(try await opened.stage(contentsOf: url, as: id)) }
      }
    } catch {
      for blob in staged { vault?.discard(blob) }
      throw .blob(error)
    }

    let held = staged
    let part = StoreImport(
      store: self, entities: contents.entities, kinds: Set(NovelForgeKind.allCases.map(\.entityKind)), guardedBy: .eachEntityAbsent,
      alongside: { database in for blob in held { try blob.record(in: database) } })
    do {
      _ = try await VaultStore.importEntities([part])
    } catch {
      for blob in staged { vault?.discard(blob) }
      throw .store(error)
    }
  }
}
