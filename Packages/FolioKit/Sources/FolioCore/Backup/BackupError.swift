import Foundation
import ShadowCore
import ShadowStore
import ShadowSync

extension FolioError.Code {
  public static let backupFormat: Self = "folio.backup.format"
  public static let backupOtherFormat: Self = "folio.backup.other_format"
  public static let backupNewer: Self = "folio.backup.newer"
  public static let backupDamaged: Self = "folio.backup.damaged"
  public static let backupTooLarge: Self = "folio.backup.too_large"
  public static let backupNotEmpty: Self = "folio.backup.not_empty"
  public static let backupNoSpace: Self = "folio.backup.no_space"
  public static let backupFile: Self = "folio.backup.file"
  public static let backupCancelled: Self = "folio.backup.cancelled"
  public static let archiveName: Self = "folio.archive.name"
}

extension FolioError {
  static let backupCancelled = FolioError(.backupCancelled, "It was stopped before it was done.")

  static let workspaceHoldsPages = FolioError(.backupNotEmpty, "The workspace holds something already, so nothing was restored.")

  static func damaged(_ reason: String) -> FolioError { FolioError(.backupDamaged, reason) }

  /// A full disk has its own code, since it is the one failure the owner can mend.
  static func file(_ error: any Error) -> FolioError {
    if let error = error as? FolioError { return error }
    return FolioError(isOutOfSpace(error as NSError) ? .backupNoSpace : .backupFile, error.localizedDescription, cause: error)
  }

  static func reading(_ error: ZipArchiveError) -> FolioError {
    let detail = error.errorDescription ?? error.code
    switch error {
    case .unreadable: return FolioError(.backupFormat, detail, cause: error)
    case .tooLarge: return FolioError(.backupTooLarge, detail, cause: error)
    case .unsupported, .damaged: return FolioError(.backupDamaged, detail, cause: error)
    }
  }

  /// A full disk found while writing the database, whose own words, in English everywhere, are all that is left of the reason by the time it gets here.
  fileprivate static func isOutOfSpace(_ error: any Error) -> Bool {
    switch error {
    case let error as FolioError: error.cause.map(isOutOfSpace) ?? false
    case BlobError.store(let inner): isOutOfSpace(inner)
    case StoreError.aborted(let inner), StoreError.reconcilerFailed(let inner): isOutOfSpace(inner)
    case StoreError.database(let text): text.contains("database or disk is full")
    case is any ShadowError: false
    default: isOutOfSpace(error as NSError)
    }
  }

  private static func isOutOfSpace(_ error: NSError) -> Bool {
    if error.domain == NSCocoaErrorDomain, error.code == CocoaError.fileWriteOutOfSpace.rawValue { return true }
    if error.domain == NSPOSIXErrorDomain, error.code == Int(ENOSPC) || error.code == Int(EDQUOT) { return true }
    return (error.userInfo[NSUnderlyingErrorKey] as? NSError).map(isOutOfSpace) ?? false
  }
}

/// How far a backup or restore is, counted within its stage.
public struct BackupProgress: Sendable, Equatable {
  public enum Stage: Sendable {
    case checking
    case records
    case files
  }

  public let stage: Stage
  public let completed: Int
  public let total: Int

  public init(_ stage: Stage, _ completed: Int, of total: Int) {
    self.stage = stage
    self.completed = completed
    self.total = total
  }

  public var fraction: Double { total > 0 ? min(Double(completed) / Double(total), 1) : 1 }
}

public typealias BackupProgressHandler = @Sendable (BackupProgress) -> Void

/// Finds an attachment's file somewhere other than this device's copy of the workspace, such as in the cloud; nil when it is nowhere.
public typealias AttachmentSource = @Sendable (BlobID) async throws -> URL?

enum BackupWork {
  /// Runs the body so that a cancelled task ends with its own code, whatever the call it was stopped in made of it.
  static func run<Value>(_ body: () async throws -> Value) async throws(FolioError) -> Value {
    do {
      return try await body()
    } catch {
      if Task.isCancelled { throw .backupCancelled }
      let wrapped = error is any ShadowError ? FolioError.wrapping(error) : .file(error)
      throw FolioError.isOutOfSpace(error) ? FolioError(.backupNoSpace, wrapped.detail, cause: error) : wrapped
    }
  }
}

extension VaultBlobs {
  /// `stage` says only in words what went wrong. A write of the same size to `spare` then says whether it was the full disk.
  func stage(contentsOf source: URL, as id: BlobID, spare: URL) async throws -> StagedBlob {
    do {
      return try await stage(contentsOf: source, as: id)
    } catch BlobError.file(let reason) {
      defer { try? FileManager.default.removeItem(at: spare) }
      try Data(contentsOf: source, options: .alwaysMapped).write(to: spare)
      throw BlobError.file(reason)
    }
  }
}
