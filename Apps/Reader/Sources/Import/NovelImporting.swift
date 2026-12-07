import Foundation
import OSLog
import ReaderCore
import ShadowCore
import UniformTypeIdentifiers

extension UTType {
  /// Novel Forge exports the reading copy under its own identifier, so the reader imports that type rather than declaring a second one for `.shadownovel`.
  nonisolated static let readingCopy = UTType(importedAs: "com.shadow.apps.novelforge.novel", conformingTo: .zip)
}

nonisolated enum ImportFileError: ShadowError, Equatable {
  case unavailable
  case busy

  var code: String {
    switch self {
    case .unavailable: "reader_import.file_unavailable"
    case .busy: "reader_import.busy"
    }
  }

  var errorDescription: String? {
    switch self {
    case .unavailable: "The file could not be opened."
    case .busy: "Another file is being imported."
    }
  }
}

nonisolated protocol NovelImporting: Sendable {
  func read(_ url: URL) async throws -> ReadingPackage
  func preview(_ package: ReadingPackage) async throws(ContentWriteError) -> ImportPreview
  func apply(_ package: ReadingPackage, preview: ImportPreview) async throws(ContentWriteError) -> ImportOutcome
}

nonisolated struct ReaderNovelImporter: NovelImporting {
  private static let coordination: OperationQueue = {
    let queue = OperationQueue()
    queue.name = "com.shadow.apps.reader.import"
    queue.qualityOfService = .userInitiated
    return queue
  }()

  let importer: ContentImporter
  var limits = ImportLimits.standard

  init(stores: ReaderStores, limits: ImportLimits = .standard) {
    importer = ContentImporter(stores: stores)
    self.limits = limits
  }

  func read(_ url: URL) async throws -> ReadingPackage {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    let intent = NSFileAccessIntent.readingIntent(with: url, options: .withoutChanges)
    let limits = limits
    return try await withCheckedThrowingContinuation { continuation in
      NSFileCoordinator().coordinate(with: [intent], queue: Self.coordination) { error in
        guard error == nil else { return continuation.resume(throwing: ImportFileError.unavailable) }
        do throws(ReaderImportError) {
          continuation.resume(returning: try NovelFileReader.read(contentsOf: intent.url, limits: limits))
        } catch {
          continuation.resume(throwing: error)
        }
      }
    }
  }

  func preview(_ package: ReadingPackage) async throws(ContentWriteError) -> ImportPreview {
    try await importer.preview(package)
  }

  func apply(_ package: ReadingPackage, preview: ImportPreview) async throws(ContentWriteError) -> ImportOutcome {
    try await importer.apply(package, preview: preview)
  }
}

nonisolated protocol ImportSideEffects: Sendable {
  func didImport(_ outcome: ImportOutcome) async
}

nonisolated struct NoImportSideEffects: ImportSideEffects {
  func didImport(_ outcome: ImportOutcome) async {}
}

/// The stored chapters are already readable when this runs; a failure only leaves them out of full-text search until the index is rebuilt.
nonisolated struct SearchIndexingSideEffects: ImportSideEffects {
  private static let log = Logger(subsystem: "com.shadow.apps.reader", category: "import")

  let indexer: ChapterIndexer
  let reads: ContentReads

  func didImport(_ outcome: ImportOutcome) async {
    do {
      let report = try await indexer.apply(outcome: outcome, reads: reads)
      if !report.failed.isEmpty { Self.log.error("chapters left out of the search index: \(report.failed.count)") }
    } catch {
      Self.log.error("search indexing failed: \(error.code, privacy: .public)")
    }
  }
}
