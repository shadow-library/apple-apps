import AccrueCore
import Foundation
import ShadowAppShell
import ShadowCore
import ShadowStore
import ShadowSync

nonisolated enum AccrueImportError: ShadowError, Equatable {
  /// Not a zip archive, or one this reader cannot open.
  case unreadable(String)
  /// A zip archive without Shadow Accrue's export in it.
  case notAnExport
  case newerVersion(Int)
  /// The records were written under a newer registry than this build reads.
  case newerRecords(String)
  case malformed(String)
  case tooLarge
  case receipt(String)
  case file(String)
  /// Sync is bringing data, waiting for a key or needs attention, so the storage may hold this vault's data already.
  case syncUnsettled

  var code: String {
    switch self {
    case .unreadable: "accrue_import.unreadable"
    case .notAnExport: "accrue_import.not_an_export"
    case .newerVersion: "accrue_import.newer_version"
    case .newerRecords: "accrue_import.newer_records"
    case .malformed: "accrue_import.malformed"
    case .tooLarge: "accrue_import.too_large"
    case .receipt: "accrue_import.receipt"
    case .file: "accrue_import.file"
    case .syncUnsettled: "accrue_import.sync_unsettled"
    }
  }

  var errorDescription: String? {
    switch self {
    case .unreadable(let reason), .newerRecords(let reason), .malformed(let reason), .receipt(let reason), .file(let reason): reason
    case .notAnExport: "The archive holds no Shadow Accrue export."
    case .newerVersion(let version): "The export is version \(version); this build reads up to version \(AccrueExportFile.currentVersion)."
    case .tooLarge: "The archive is larger than a restore takes."
    case .syncUnsettled: "Sync has not settled."
    }
  }
}

/// Where a restore keeps the receipt images it read from the archive until they are in the vault: one folder at a time in the app's temporary directory,
/// removed when the restore ends or is cancelled and at the next launch.
nonisolated struct AccrueRestores: Sendable {
  let directory: URL

  static var live: AccrueRestores {
    AccrueRestores(directory: FileManager.default.temporaryDirectory.appending(path: AccrueTemporaryFolder.name("restores"), directoryHint: .isDirectory))
  }

  static func clearLeftovers() {
    live.clear()
  }

  func clear() {
    try? FileManager.default.removeItem(at: directory)
  }
}

/// What the confirmation shows before anything is written, with the contents the restore writes.
nonisolated struct AccrueRestorePreview: Sendable {
  let contents: AccrueRestoreContents
  let generatedAt: Date?
  let appVersion: String
  let vaultContents: VaultContents
  let receiptImages: Int
  let receiptsWithoutImage: Int
}

extension AccrueRestorePreview: Equatable {
  static func == (lhs: AccrueRestorePreview, rhs: AccrueRestorePreview) -> Bool {
    lhs.generatedAt == rhs.generatedAt && lhs.appVersion == rhs.appVersion && lhs.vaultContents == rhs.vaultContents
      && lhs.receiptImages == rhs.receiptImages && lhs.receiptsWithoutImage == rhs.receiptsWithoutImage
  }
}

/// Reads an archive `AccrueExporter` made (or the owner zipped again) as untrusted input: sizes are bounded before anything is inflated, the export is
/// found only at the archive's root or in one folder, receipt images only at the exact path the export names for their blob, symbolic links are refused,
/// and every check runs before the restore writes anything. Receipt images are copied into `AccrueRestores` under their blob id, never under a name
/// from the archive.
nonisolated enum AccrueImporter {
  static let maximumArchiveBytes = 2 * 1024 * 1024 * 1024
  static let maximumManifestBytes = 256 * 1024 * 1024
  static let maximumImageBytes = 1024 * 1024 * 1024
  static let maximumEntries = 60_000
  private static let archiveName = "archive.zip"

  /// The picked file is copied under file coordination into the restores folder first, so a file provider's copy is whole and nothing maps a file another
  /// process may change; the copy goes once the images are out.
  @concurrent
  static func read(_ archive: URL, into restores: AccrueRestores) async throws(AccrueImportError) -> AccrueRestorePreview {
    restores.clear()
    let work = restores.directory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    do {
      try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
    } catch {
      throw .file(error.localizedDescription)
    }
    let local = work.appending(path: archiveName, directoryHint: .notDirectory)
    defer { try? FileManager.default.removeItem(at: local) }
    do throws(AccrueImportError) {
      try copy(archive, to: local)
      return try read(local, extractingInto: work)
    } catch {
      restores.clear()
      throw error
    }
  }

  private static func copy(_ archive: URL, to local: URL) throws(AccrueImportError) {
    var coordination: NSError?
    var failure: AccrueImportError?
    NSFileCoordinator().coordinate(readingItemAt: archive, options: .withoutChanges, error: &coordination) { readable in
      guard let size = try? readable.resourceValues(forKeys: [.fileSizeKey]).fileSize else {
        failure = .unreadable("the file cannot be read")
        return
      }
      guard size <= maximumArchiveBytes else {
        failure = .tooLarge
        return
      }
      do {
        try FileManager.default.copyItem(at: readable, to: local)
      } catch {
        failure = .file(error.localizedDescription)
      }
    }
    if let coordination { throw .unreadable(coordination.localizedDescription) }
    if let failure { throw failure }
  }

  private static func read(_ archive: URL, extractingInto work: URL) throws(AccrueImportError) -> AccrueRestorePreview {
    let zip: ZipArchive
    do {
      zip = try ZipArchive(contentsOf: archive, maximumBytes: maximumArchiveBytes, maximumEntries: maximumEntries)
    } catch {
      throw error.importError
    }
    let (manifest, folder) = try locateManifest(in: zip)
    let file: AccrueExportFile
    do {
      file = try JSONDecoder().decode(AccrueExportFile.self, from: try zip.contents(of: manifest, maximumBytes: maximumManifestBytes))
    } catch let error as ZipArchiveError {
      throw error.importError
    } catch {
      throw .malformed("accrue-export.json does not decode: \(String(describing: error).prefix(200))")
    }
    var listed = 0
    for image in file.receiptImages where image.file != nil {
      guard (1...ReceiptPhoto.maximumBytes).contains(image.byteCount) else { throw .receipt("receipt image \(image.blob) is larger than a receipt image can be") }
      let (sum, overflow) = listed.addingReportingOverflow(image.byteCount)
      guard !overflow, sum <= maximumImageBytes else { throw .tooLarge }
      listed = sum
    }
    let preview = try self.preview(of: file) { image throws(AccrueImportError) in try extract(image, from: zip, folder: folder, into: work) }
    try check(preview.contents)
    return preview
  }

  private static func check(_ contents: AccrueRestoreContents) throws(AccrueImportError) {
    do {
      try AccrueRestore.check(contents)
    } catch {
      switch error {
      case .registryTooNew: throw .newerRecords(error.errorDescription ?? error.code)
      case .receipt(let reason): throw .receipt(reason)
      default: throw .malformed(error.errorDescription ?? error.code)
      }
    }
  }

  /// The archive's own name for the export is never trusted: the restore takes `accrue-export.json` from the root or from the one folder that holds it.
  private static func locateManifest(in zip: ZipArchive) throws(AccrueImportError) -> (ZipArchive.Entry, folder: String) {
    let found = zip.entries.values.filter { entry in
      let parts = entry.name.split(separator: "/", omittingEmptySubsequences: false)
      return parts.last.map(String.init) == AccrueExportFile.fileName && parts.count <= 2 && !entry.name.hasPrefix("__MACOSX/")
    }
    guard let manifest = found.first else { throw .notAnExport }
    guard found.count == 1 else { throw .malformed("the archive holds more than one export") }
    guard !manifest.isSymbolicLink else { throw .malformed("the export is a symbolic link") }
    return (manifest, String(manifest.name.dropLast(AccrueExportFile.fileName.count)))
  }

  private static func extract(
    _ image: AccrueExportFile.ReceiptImage, from zip: ZipArchive, folder: String, into work: URL
  ) throws(AccrueImportError) -> AccrueRestoreContents.ReceiptImage? {
    guard let path = image.file else { return nil }
    guard let blob = BlobID(image.blob) else { throw .receipt("a receipt image names no blob id") }
    guard isImagePath(path, of: blob) else { throw .receipt("receipt image \(blob) is not where an export keeps it") }
    guard image.byteCount > 0, image.byteCount <= ReceiptPhoto.maximumBytes else { throw .receipt("receipt image \(blob) is larger than a receipt image can be") }
    guard let entry = zip.entries[folder + path] else { throw .receipt("receipt image \(blob) is missing from the archive") }
    guard !entry.isSymbolicLink, !entry.isDirectory else { throw .receipt("receipt image \(blob) is not a file") }
    guard entry.size == image.byteCount else { throw .receipt("receipt image \(blob) is not the size the export records") }
    let url = work.appending(path: blob.description, directoryHint: .notDirectory)
    do {
      try zip.contents(of: entry, maximumBytes: ReceiptPhoto.maximumBytes).write(to: url, options: [.withoutOverwriting, .completeFileProtectionUntilFirstUserAuthentication])
    } catch let error as ZipArchiveError {
      throw .receipt("receipt image \(blob) is damaged: \(error.importError.errorDescription ?? "")")
    } catch {
      throw .file(error.localizedDescription)
    }
    return AccrueRestoreContents.ReceiptImage(blob: blob, file: url)
  }

  /// `receipts/<blob id>` with at most one short extension of lower-case letters and digits, as `AccrueExporter` names it; nothing else can traverse.
  static func isImagePath(_ path: String, of blob: BlobID) -> Bool {
    let prefix = "\(AccrueExportFile.receiptsFolder)/\(blob.description)"
    guard path.utf8.starts(with: prefix.utf8) else { return false }
    let rest = path.utf8.dropFirst(prefix.utf8.count)
    guard let dot = rest.first else { return true }
    let ext = rest.dropFirst()
    return dot == UInt8(ascii: ".") && (1...10).contains(ext.count)
      && ext.allSatisfy { (UInt8(ascii: "a")...UInt8(ascii: "z")).contains($0) || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }
  }

  /// The file's contents as the restore writes them, checked for shape; `image` turns each listed receipt image into a file the restore can stage. A file
  /// written under a newer registry is refused before its kinds are read, since its new kinds are unknown here.
  static func preview(
    of file: AccrueExportFile, image: (AccrueExportFile.ReceiptImage) throws(AccrueImportError) -> AccrueRestoreContents.ReceiptImage?
  ) throws(AccrueImportError) -> AccrueRestorePreview {
    guard file.format == AccrueExportFile.format else { throw .notAnExport }
    guard file.version <= AccrueExportFile.currentVersion else { throw .newerVersion(file.version) }
    guard file.version >= 1 else { throw .malformed("version \(file.version) was never written") }
    guard file.registryVersion <= AccrueSchema.version else {
      let refusal = AccrueRestoreError.registryTooNew(found: file.registryVersion, supported: AccrueSchema.version)
      throw .newerRecords(refusal.errorDescription ?? refusal.code)
    }
    var entities = [ImportedEntity]()
    for section in file.kinds { entities += try self.entities(of: section) }
    var images = [AccrueRestoreContents.ReceiptImage]()
    for listed in file.receiptImages {
      if let extracted = try image(listed) { images.append(extracted) }
    }
    return AccrueRestorePreview(
      contents: AccrueRestoreContents(registryVersion: file.registryVersion, entities: entities, receiptImages: images),
      generatedAt: try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(file.generatedAt), appVersion: file.appVersion,
      vaultContents: vaultContents(of: entities), receiptImages: images.count, receiptsWithoutImage: file.receiptImages.count - images.count)
  }

  private static func entities(of section: AccrueExportFile.Kind) throws(AccrueImportError) -> [ImportedEntity] {
    guard let kind = EntityKind(section.kind), let schema = AccrueSchema.registry[kind], AccrueRestore.dataKinds.contains(kind) else {
      throw .malformed("kind \(section.kind) is not one an export holds")
    }
    guard AccrueExporter.shape(schema.shape) == section.shape else { throw .malformed("kind \(section.kind) is not shaped \(section.shape.rawValue)") }
    var records = [ImportedEntity]()
    var appended = [(clock: HLCTimestamp, entity: ImportedEntity)]()
    for entry in section.entries {
      guard let key = EntityKey(entry.key) else { throw .malformed("an entry of \(section.kind) has no valid key") }
      let ref = EntityRef(kind: kind, key: key)
      switch section.shape {
      case .record:
        guard let fields = entry.fields, entry.item == nil, entry.clock == nil else { throw malformed(ref) }
        records.append(.record(ref, fields: fields))
      case .appended:
        guard let item = entry.item, entry.fields == nil, let clock = entry.clock.flatMap({ HLCTimestamp($0) }) else { throw malformed(ref) }
        appended.append((clock, .appended(ref, item: item)))
      }
    }
    return records + appended.sorted { ($0.clock, $0.entity.ref) < ($1.clock, $1.entity.ref) }.map(\.entity)
  }

  private static func malformed(_ ref: EntityRef) -> AccrueImportError {
    .malformed("\(ref.kind)/\(ref.key) is not shaped as its kind is exported")
  }

  /// Counted as the export and deletion screens count a vault: live records, every appended item.
  private static func vaultContents(of entities: [ImportedEntity]) -> VaultContents {
    var counts = [AccrueKind: Int]()
    for entity in entities {
      guard let kind = AccrueKind(entity.ref.kind) else { continue }
      if case .record(_, let fields) = entity, fields["removed"] == .bool(true) { continue }
      counts[kind, default: 0] += 1
    }
    return VaultContents(counts: counts)
  }
}

extension ZipArchiveError {
  nonisolated fileprivate var importError: AccrueImportError {
    switch self {
    case .tooLarge: .tooLarge
    case .unreadable(let reason), .unsupported(let reason), .damaged(let reason): .unreadable(reason)
    }
  }
}
