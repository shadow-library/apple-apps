import Foundation
import GRDB
import ShadowCore
import ShadowStore

public enum UpdateError: ShadowError {
  case catalog(CatalogError)
  case content(ContentWriteError)
  case contentRead(ContentReadError)
  case bundle(ReaderImportError)
  case library(LibraryError)
  case store(StoreError)
  case record(ReaderRecordError)
  case sourceNotFound(UUID)
  case notInLibrary(NovelID)
  case notInCatalog(NovelID)
  case bundleMismatch(expected: NovelID, found: NovelID)
  case alreadyRunning(NovelID)
  case outOfSpace(needed: Int, available: Int?)
  case exceedsLimit(UpdateLimit)
  case downloadMissing
  case downloadUnreadable
  case folderUnavailable
  case cancelled

  public var code: String {
    switch self {
    case .catalog(let error): error.code
    case .content(let error): error.code
    case .contentRead(let error): error.code
    case .bundle(let error): error.code
    case .library(let error): error.code
    case .store(let error): error.code
    case .record(let error): error.code
    case .sourceNotFound: "reader_update.source_not_found"
    case .notInLibrary: "reader_update.not_in_library"
    case .notInCatalog: Self.notInCatalogCode
    case .bundleMismatch: "reader_update.bundle_mismatch"
    case .alreadyRunning: "reader_update.already_running"
    case .outOfSpace: "reader_update.out_of_space"
    case .exceedsLimit: "reader_update.exceeds_limit"
    case .downloadMissing: "reader_update.download_missing"
    case .downloadUnreadable: "reader_update.download_unreadable"
    case .folderUnavailable: "reader_update.folder_unavailable"
    case .cancelled: "reader_update.cancelled"
    }
  }

  public var errorDescription: String? {
    switch self {
    case .catalog(let error): error.errorDescription
    case .content(let error): error.errorDescription
    case .contentRead(let error): error.errorDescription
    case .bundle(let error): error.errorDescription
    case .library(let error): error.errorDescription
    case .store(let error): error.errorDescription
    case .record(let error): error.errorDescription
    case .sourceNotFound: "The catalog this novel comes from is no longer in the library."
    case .notInLibrary(let novel): "\(novel) is not in the library."
    case .notInCatalog(let novel): "The catalog no longer lists \(novel)."
    case .bundleMismatch(let expected, let found): "The catalog’s download holds \(found) where \(expected) was expected."
    case .alreadyRunning(let novel): "\(novel) is already being updated."
    case .outOfSpace: "There is not enough storage left to keep the update."
    case .exceedsLimit(let limit): limit.description
    case .downloadMissing: "A downloaded file is missing, so the update was not applied."
    case .downloadUnreadable: "A downloaded file could not be read, so the update was not applied."
    case .folderUnavailable: "The folder for downloads could not be made."
    case .cancelled: "The update was cancelled."
    }
  }

  static let notInCatalogCode = "reader_update.not_in_catalog"

  public var isCancellation: Bool {
    switch self {
    case .cancelled, .catalog(.cancelled): true
    default: false
    }
  }

  var isGone: Bool {
    switch self {
    case .notInCatalog, .catalog(.notFound): true
    default: false
    }
  }

  /// Whether reaching the catalog failed, rather than one novel's own documents: only then is the source's checked instant held back, since checking
  /// again cannot mend a novel's content until the catalog changes it, which the feed then lists.
  var holdsBackCheck: Bool {
    switch self {
    case .catalog(let error):
      switch error {
      case .unsafePath, .wrongFormat, .unsupportedVersion, .malformed, .tooLarge, .notFound, .hashMismatch, .sizeMismatch, .identityMismatch: false
      default: true
      }
    case .notInCatalog, .exceedsLimit, .record, .bundleMismatch: false
    default: true
    }
  }

  init(_ error: CatalogError) {
    switch error {
    case .cancelled: self = .cancelled
    case .outOfSpace: self = .outOfSpace(needed: 0, available: nil)
    default: self = .catalog(error)
    }
  }

  init(_ error: ContentWriteError) {
    switch error {
    case .store(.aborted(let inner as UpdateError)): self = inner
    default: self = .content(error)
    }
  }

  init(storing error: any Error) {
    switch error {
    case let error as UpdateError: self = error
    case let error as CatalogError: self.init(error)
    case let error as ReaderRecordError: self = .record(error)
    case let error as LibraryError: self = .library(error)
    case StoreError.aborted(let inner): self.init(storing: inner)
    case let error as StoreError: self = .store(error)
    case let error as DatabaseError: self = .store(.database("SQLite error \(error.extendedResultCode.rawValue): \(error.message ?? "no message")"))
    case is CancellationError: self = .cancelled
    default: self = .store(.aborted(error))
    }
  }
}
