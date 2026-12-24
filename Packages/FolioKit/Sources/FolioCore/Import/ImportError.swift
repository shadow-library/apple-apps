import Foundation
import ShadowCore

extension FolioError.Code {
  /// The one file that was chosen cannot be opened, or is no archive this build reads.
  public static let importUnreadable: Self = "folio.import.unreadable"
  /// More files, bytes or pages than `ImportLimits` allows, or more cells than one database may have. Nothing was written.
  public static let importTooLarge: Self = "folio.import.too_large"
  /// The file is a backup or a file of pages of this app, which `ImportSource` tells apart.
  public static let importNative: Self = "folio.import.native"
  /// The files changed or went away between the plan and the import.
  public static let importOutdated: Self = "folio.import.outdated"
  public static let importNoSpace: Self = "folio.import.no_space"
  public static let importFile: Self = "folio.import.file"
  public static let importCancelled: Self = "folio.import.cancelled"
}

extension FolioError {
  static func importTooLarge(_ found: Int, _ limit: Int, _ unit: String) -> FolioError {
    FolioError(.importTooLarge, "There are \(found) \(unit) to import; at most \(limit) are read at once.")
  }

  static func opening(_ error: ZipArchiveError) -> FolioError {
    FolioError(error == .tooLarge ? .importTooLarge : .importUnreadable, error.errorDescription ?? error.code, cause: error)
  }
}

enum ImportWork {
  /// Runs the body so that a cancelled task ends with its own code, whatever the call it was stopped in made of it.
  static func run<Value>(_ body: () async throws -> Value) async throws(FolioError) -> Value {
    do {
      return try await body()
    } catch {
      if Task.isCancelled { throw FolioError(.importCancelled, "It was stopped before it was done.") }
      if let error = error as? ZipArchiveError { throw .opening(error) }
      let failure = error is any ShadowError ? FolioError.wrapping(error) : .file(error)
      switch failure.reason {
      case .backupNoSpace: throw FolioError(.importNoSpace, failure.detail, cause: error)
      case .backupFile: throw FolioError(.importFile, failure.detail, cause: error)
      default: throw failure
      }
    }
  }
}

/// How much one import may hold. Files from elsewhere are read by these bounds, whatever they say about themselves.
public struct ImportLimits: Hashable, Sendable {
  /// Folders nested more deeply are left out.
  public static let depth = 32

  public var files = 100_000
  /// All pages, folders, databases and rows together.
  public var pages = 100_000
  /// What all files that are read hold, unpacked.
  public var bytes = 8 << 30
  /// The same of texts and tables alone, which are kept in memory.
  public var textBytes = 512 << 20
  /// An archive within an archive, as large exports have them.
  public var nestedArchiveBytes = 1 << 30
  /// The most one attachment may have.
  public var attachmentBytes = 64 << 20
  /// How much a single text or table may hold.
  public var markup = MarkupLimits()

  public init() {}
}

/// How far a plan or an import is, counted within its stage.
public struct ImportProgress: Sendable, Equatable {
  public enum Stage: Sendable {
    /// Pages and tables are read, counted by file.
    case reading
    /// Attachments are put into the workspace, counted in bytes.
    case attachments
    /// Pages are written, counted by page.
    case pages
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

public typealias ImportProgressHandler = @Sendable (ImportProgress) -> Void
