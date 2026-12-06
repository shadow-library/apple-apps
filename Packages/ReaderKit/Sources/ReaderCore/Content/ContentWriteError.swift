import ShadowCore
import ShadowStore
import ShadowSync

public enum ContentWriteError: ShadowError {
  case blob(BlobError)
  case store(StoreError)
  case record(ReaderRecordError)
  case previewOutdated
  case previewMismatch
  case chapterIdentityConflict(ChapterID)
  case invalidPackage(String)
  case importInProgress(NovelID)

  public var code: String {
    switch self {
    case .blob(let error): error.code
    case .store(let error): error.code
    case .record(let error): error.code
    case .previewOutdated: "reader_content.preview_outdated"
    case .previewMismatch: "reader_content.preview_mismatch"
    case .chapterIdentityConflict: "reader_content.chapter_identity_conflict"
    case .invalidPackage: "reader_content.invalid_package"
    case .importInProgress: "reader_content.import_in_progress"
    }
  }

  public var errorDescription: String? {
    switch self {
    case .blob(let error): error.errorDescription
    case .store(let error): error.errorDescription
    case .record(let error): error.errorDescription
    case .previewOutdated: "The library changed after the preview was made."
    case .previewMismatch: "The preview was made for another reading copy."
    case .chapterIdentityConflict(let chapter): "Two chapters of the reading copy would be stored as chapter \(Untrusted.excerpt(chapter.text))."
    case .invalidPackage(let reason): "The reading copy cannot be imported: \(reason)."
    case .importInProgress(let novel): "\(novel) is already being imported."
    }
  }

  static func failure(_ error: StoreError) -> ContentWriteError {
    guard case .aborted(let underlying) = error else { return .store(error) }
    if let failure = underlying as? ContentWriteError { return failure }
    if let failure = underlying as? ReaderRecordError { return .record(failure) }
    return .store(error)
  }
}
