import Foundation
import ShadowCore
import ShadowStore
import ShadowSync

public enum ProjectArchiveError: ShadowError, Equatable {
  case novelNotFound(UUID)
  case notAnArchive
  case unreadable(String)
  case newerVersion(Int)
  case newerRecords(Int)
  case malformed(String)
  case tooLarge
  case novelAlreadyHere(UUID)
  /// A deleted project's ids are dead for good in the library it was deleted from.
  case novelDeletedHere(UUID)
  case entity(EntityArchiveError)
  case blob(BlobError)
  case zip(ZipArchiveError)
  case file(String)
  case store(StoreError)

  public var code: String {
    switch self {
    case .novelNotFound: "project_archive.novel_not_found"
    case .notAnArchive: "project_archive.not_an_archive"
    case .unreadable: "project_archive.unreadable"
    case .newerVersion: "project_archive.newer_version"
    case .newerRecords: "project_archive.newer_records"
    case .malformed: "project_archive.malformed"
    case .tooLarge: "project_archive.too_large"
    case .novelAlreadyHere: "project_archive.novel_already_here"
    case .novelDeletedHere: "project_archive.novel_deleted_here"
    case .entity(let error): error.code
    case .blob(let error): error.code
    case .zip(let error): error.code
    case .file: "project_archive.file"
    case .store(let error): error.code
    }
  }

  public var errorDescription: String? {
    switch self {
    case .novelNotFound(let novel): "Project \(novel.uuidString) not found"
    case .notAnArchive: "The file holds no Novel Forge project."
    case .unreadable(let reason), .malformed(let reason), .file(let reason): reason
    case .newerVersion(let version): "The archive is version \(version); this build reads up to version \(ProjectArchiveFile.currentVersion)."
    case .newerRecords(let version): "The archive's records were written by a newer version of the app (schema \(version)); update the app to import it."
    case .tooLarge: "The archive is larger than an import takes."
    case .novelAlreadyHere: "This project is already in the library."
    case .novelDeletedHere: "This project was deleted from this library, which cannot take it back."
    case .entity(let error): error.errorDescription
    case .blob(let error): error.errorDescription
    case .zip(let error): error.errorDescription
    case .store(let error): error.errorDescription
    }
  }

  public static func == (left: ProjectArchiveError, right: ProjectArchiveError) -> Bool {
    left.code == right.code && left.errorDescription == right.errorDescription
  }
}
