import Foundation
import ShadowCore
import ShadowStore
import ShadowSync

/// An archive opened as untrusted input. Its list of entries and its manifest are checked at once, and an entry's bytes against the manifest whenever they are read,
/// so nothing depends on the file staying the same after it was looked at. No path in the file ever becomes a path on this device.
struct ArchiveReader {
  private static let maximumManifestBytes = 64 * 1024 * 1024
  private static let maximumPartBytes = 64 * 1024 * 1024
  /// As large as an attachment gets here. One is held whole in memory while it is checked, however small a file makes it look.
  private static let maximumFileBytes = SyncConfiguration.defaultMaximumBlobBytes

  let manifest: ArchiveManifest
  private let zip: ZipArchive
  /// The one folder everything may be in, which is what unpacking and packing the file again leaves.
  private let folder: String

  init(_ url: URL, as format: ArchiveFormat) throws(FolioError) {
    guard FileManager.default.isReadableFile(atPath: url.path(percentEncoded: false)) else { throw FolioError(.backupFile, "The file cannot be opened.") }
    do throws(ZipArchiveError) {
      zip = try ZipArchive(contentsOf: url, maximumBytes: ZipLimits.standard.bytes, maximumEntries: ZipLimits.standard.entries)
    } catch {
      throw .reading(error)
    }
    let found = zip.entries.values.filter { entry in
      let parts = entry.name.split(separator: "/", omittingEmptySubsequences: false)
      return parts.count <= 2 && parts.last.map(String.init) == ArchiveManifest.fileName && parts.first != "__MACOSX"
    }
    guard let entry = found.first else { throw FolioError(.backupFormat, "The file was not made by Shadow Folio.") }
    guard found.count == 1 else { throw .damaged("the file holds more than one \(ArchiveManifest.fileName)") }
    if let entry = zip.entries.values.first(where: { $0.isSymbolicLink || !ArchiveName.isSafePath($0.name) }) {
      throw .damaged("the entry \"\(entry.name.prefix(80))\" is not one an archive may hold")
    }
    folder = String(entry.name.dropLast(ArchiveManifest.fileName.count))
    let header: Data
    do throws(ZipArchiveError) {
      header = try zip.contents(of: entry, maximumBytes: Self.maximumManifestBytes)
    } catch {
      throw .reading(error)
    }
    manifest = try .decoded(header, as: format)
    for part in manifest.parts { _ = try self.entry(part.name, bytes: part.bytes, at: Self.maximumPartBytes) }
    guard manifest.parts.reduce(0, { $0 + $1.bytes }) <= ArchiveBuilder.maximumRecordBytes else {
      throw FolioError(.backupTooLarge, "The file holds more records than can be read.")
    }
    for file in manifest.includedFiles { _ = try self.entry(ArchiveManifest.fileName(of: file.blob), bytes: file.bytes ?? 0, at: Self.maximumFileBytes) }
  }

  /// The records of a part, checked against the schema.
  func records(_ part: ArchiveManifest.Part) throws(FolioError) -> [ImportedEntity] {
    let data = try contents(part.name, bytes: part.bytes, digest: part.digest)
    let entities: [ImportedEntity]
    do {
      let section = try ArchiveRecords.decode(data)
      guard section.kind == part.kind.rawValue, section.entries.count == part.entries else { throw FolioError.damaged("\(part.name) does not hold what the file says") }
      entities = try EntityArchive.entities(of: [section], registry: FolioSchema.registry)
    } catch let error as FolioError {
      throw error
    } catch {
      throw .damaged("\(part.name) does not decode: \((error as? any ShadowError)?.errorDescription ?? String(describing: type(of: error)))")
    }
    for entity in entities { if let refusal = FolioSchema.registry.importRefusal(of: entity) { throw .damaged(refusal) } }
    return entities
  }

  func content(of file: ArchiveManifest.File) throws(FolioError) -> Data {
    try contents(ArchiveManifest.fileName(of: file.blob), bytes: file.bytes ?? 0, digest: file.digest ?? "")
  }

  /// Reads every entry through once.
  func verify(_ progress: BackupProgressHandler) throws {
    let files = manifest.includedFiles
    let total = manifest.parts.count + files.count
    for (index, part) in manifest.parts.enumerated() {
      try Task.checkCancellation()
      _ = try contents(part.name, bytes: part.bytes, digest: part.digest)
      progress(BackupProgress(.checking, index + 1, of: total))
    }
    for (index, file) in files.enumerated() {
      try Task.checkCancellation()
      _ = try content(of: file)
      progress(BackupProgress(.checking, manifest.parts.count + index + 1, of: total))
    }
  }

  private func contents(_ name: String, bytes: Int, digest: String) throws(FolioError) -> Data {
    let entry = try entry(name, bytes: bytes, at: bytes)
    let data: Data
    do throws(ZipArchiveError) {
      data = try zip.contents(of: entry, maximumBytes: bytes)
    } catch {
      throw .reading(error)
    }
    guard sha256Hex(data) == digest else { throw .damaged("\(name) does not match its checksum") }
    return data
  }

  private func entry(_ name: String, bytes: Int, at maximum: Int) throws(FolioError) -> ZipArchive.Entry {
    guard let entry = zip.entries[folder + name], !entry.isDirectory else { throw .damaged("\(name) is missing from the file") }
    guard entry.size == bytes else { throw .damaged("\(name) is not the size the file says") }
    guard bytes <= maximum else { throw FolioError(.backupTooLarge, "\(name) is larger than can be read.") }
    return entry
  }
}

/// Looks into a backup without writing anything.
public enum BackupReader {
  /// Reads the whole file through, checking every record and attachment against its checksum, and says what is in it. Restoring checks everything again.
  @concurrent
  public static func inspect(_ url: URL, progress: @escaping BackupProgressHandler = { _ in }) async throws(FolioError) -> BackupSummary {
    try await BackupWork.run {
      let reader = try ArchiveReader(url, as: .backup)
      try reader.verify(progress)
      return BackupSummary(reader.manifest)
    }
  }
}
