import AccrueCore
import Foundation
import OSLog
import ShadowAppShell
import ShadowCore
import ShadowStore
import ShadowSync
import UniformTypeIdentifiers

nonisolated enum AccrueExportError: ShadowError, Equatable {
  case store(String)
  case file(String)

  var code: String {
    switch self {
    case .store: "accrue_export.store"
    case .file: "accrue_export.file"
    }
  }

  var errorDescription: String? {
    switch self {
    case .store(let reason), .file(let reason): reason
    }
  }
}

/// The names of the folders exports and restores keep files in, in the app's temporary directory; a UI test's are its own, so its launch never clears an
/// archive of the owner's that waits in the same container.
nonisolated enum AccrueTemporaryFolder {
  static func name(_ purpose: String) -> String {
    #if DEBUG
      name(purpose, in: AccrueUITestMode.current)
    #else
      owner(purpose)
    #endif
  }

  static func owner(_ purpose: String) -> String { "\(AppIdentity.accrue.id).\(purpose)" }
}

/// Where archives wait to be saved or shared: one at a time, in the app's temporary directory, cleared before the next and when the vault is deleted.
nonisolated struct AccrueExports: Sendable {
  let directory: URL

  static var live: AccrueExports {
    AccrueExports(directory: FileManager.default.temporaryDirectory.appending(path: AccrueTemporaryFolder.name("exports"), directoryHint: .isDirectory))
  }

  /// At launch: an archive an earlier run left (quit or stopped before it was cleared) holds the owner's spending in plain text.
  static func clearLeftovers() {
    do {
      try live.clear()
    } catch {
      Logger(subsystem: AppIdentity.accrue.id, category: "export").error("A waiting archive was not removed code=\(error.code, privacy: .public)")
    }
  }

  func clear(fileManager: FileManager = .default) throws(AccrueExportError) {
    guard fileManager.fileExists(atPath: directory.path(percentEncoded: false)) else { return }
    do {
      try fileManager.removeItem(at: directory)
    } catch {
      throw .file(error.localizedDescription)
    }
  }
}

/// A zip archive on this device: `accrue-export.json` and the receipt images this device holds, zipped by the system's file coordinator, so no
/// archiver beyond Foundation is needed.
nonisolated struct AccrueExportArchive: Equatable, Sendable {
  let url: URL
  let missingImages: Int

  var fileName: String { url.lastPathComponent }
}

nonisolated enum AccrueExporter {
  @concurrent
  static func archive(
    of store: VaultStore, at now: Date, appVersion: String, into exports: AccrueExports, fileManager: FileManager = .default
  ) async throws(AccrueExportError) -> AccrueExportArchive {
    try exports.clear(fileManager: fileManager)
    let name = "accrue-export-\(now.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day()))"
    let work = exports.directory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    let folder = work.appending(path: name, directoryHint: .isDirectory)
    defer { try? fileManager.removeItem(at: work) }
    let receipts = try await receipts(in: store)
    var images = [AccrueExportFile.ReceiptImage]()
    do {
      try fileManager.createDirectory(at: folder.appending(path: AccrueExportFile.receiptsFolder), withIntermediateDirectories: true)
      for receipt in receipts {
        var file: String?
        if let held = receipt.held {
          let path = "\(AccrueExportFile.receiptsFolder)/\(receipt.image.blob)\(fileExtension(of: receipt.image.contentType))"
          try fileManager.copyItem(at: held, to: folder.appending(path: path))
          file = path
        }
        images.append(
          AccrueExportFile.ReceiptImage(
            receipt: receipt.image.receipt, blob: receipt.image.blob, contentType: receipt.image.contentType, byteCount: receipt.image.byteCount, file: file))
      }
    } catch {
      throw .file(error.localizedDescription)
    }
    let file = try await self.file(of: store, at: now, appVersion: appVersion, receiptImages: images)
    do {
      try encode(file).write(to: folder.appending(path: AccrueExportFile.fileName), options: .atomic)
    } catch {
      throw .file(error.localizedDescription)
    }
    let archive = exports.directory.appending(path: "\(name).zip", directoryHint: .notDirectory)
    try zip(folder, to: archive, fileManager: fileManager)
    return AccrueExportArchive(url: archive, missingImages: images.count { $0.file == nil })
  }

  static func file(
    of store: VaultStore, at now: Date, appVersion: String, receiptImages: [AccrueExportFile.ReceiptImage]
  ) async throws(AccrueExportError) -> AccrueExportFile {
    AccrueExportFile(
      format: AccrueExportFile.format, version: AccrueExportFile.currentVersion, generatedAt: now.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)),
      appVersion: appVersion, registryVersion: store.registry.version, kinds: try await kinds(in: store), receiptImages: receiptImages)
  }

  static func encode(_ file: AccrueExportFile) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    return try encoder.encode(file)
  }

  private static func kinds(in store: VaultStore) async throws(AccrueExportError) -> [AccrueExportFile.Kind] {
    let schemas = store.registry.schemas.filter { !$0.kind.rawValue.hasPrefix(AccrueExportFile.excludedKindPrefix) }
    do {
      return try await store.read { transaction in
        try schemas.map { schema in
          guard let shape = shape(schema.shape) else { throw AccrueExportError.store("kind \(schema.kind) has a shape no export writes") }
          let entries = try transaction.states(ofKind: schema.kind, scope: .vault).sorted { $0.ref < $1.ref }.compactMap { entry(of: $0.ref, $0.state) }
          return AccrueExportFile.Kind(kind: schema.kind.rawValue, shape: shape, entries: entries)
        }
      }
    } catch {
      throw .store(error.code)
    }
  }

  private static func entry(of ref: EntityRef, _ state: EntityState) -> AccrueExportFile.Entry? {
    switch state {
    case .purged, .revisioned: nil
    case .record(let record):
      AccrueExportFile.Entry(key: ref.key.rawValue, fields: Dictionary(record.fields.map { ($0.key.value, $0.value.value) }) { first, _ in first })
    case .appended(let appended): AccrueExportFile.Entry(key: ref.key.rawValue, item: appended.item, clock: appended.clock.description)
    }
  }

  static func shape(_ shape: EntityShape) -> AccrueExportFile.Shape? {
    switch shape {
    case .record: .record
    case .appended: .appended
    case .revisioned: nil
    }
  }

  private struct HeldReceipt: Sendable {
    let image: AccrueExportFile.ReceiptImage
    let held: URL?
  }

  /// Removed receipts are exported too, as their records are; an image whose blob this device lacks, or a store with no files, is listed without one.
  private static func receipts(in store: VaultStore) async throws(AccrueExportError) -> [HeldReceipt] {
    let listing: AccrueListing<AccrueEntry<ReceiptRecord>>
    do {
      listing = try await store.read { transaction in try ReceiptRecord.listing(in: transaction) }
    } catch {
      throw .store(error.code)
    }
    let blobs = try? VaultBlobs(store: store)
    var receipts = [HeldReceipt]()
    for receipt in listing.entries.map(\.record) {
      let held: URL?
      if let blobs, let id = BlobID(receipt.blob.name) { held = try? await blobs.localURL(of: id) } else { held = nil }
      let image = AccrueExportFile.ReceiptImage(
        receipt: receipt.ref.key.rawValue, blob: receipt.blob.name, contentType: receipt.contentType, byteCount: receipt.byteCount, file: nil)
      receipts.append(HeldReceipt(image: image, held: held))
    }
    return receipts
  }

  private static func fileExtension(of contentType: String) -> String {
    UTType(mimeType: contentType)?.preferredFilenameExtension.map { ".\($0)" } ?? ""
  }

  /// A directory read "for uploading" is handed over as a zip of its contents, which is unlinked once the accessor returns, so it is moved out inside.
  private static func zip(_ folder: URL, to archive: URL, fileManager: FileManager) throws(AccrueExportError) {
    var coordination: NSError?
    var moved: (any Error)?
    NSFileCoordinator().coordinate(readingItemAt: folder, options: .forUploading, error: &coordination) { zipped in
      do {
        try fileManager.moveItem(at: zipped, to: archive)
      } catch {
        moved = error
      }
    }
    if let failure = coordination ?? moved { throw .file(failure.localizedDescription) }
  }
}
