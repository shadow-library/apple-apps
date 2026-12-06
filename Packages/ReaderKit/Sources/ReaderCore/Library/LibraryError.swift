import Foundation
import ShadowCore
import ShadowStore

public enum LibraryError: ShadowError {
  case store(StoreError)
  case record(ReaderRecordError)
  case content(any Error)
  case notInLibrary(NovelID)
  case shelfNotFound(UUID)
  case bookmarkNotFound(UUID)
  case sourceNotFound(UUID)
  case duplicateSource(SourceURL)
  case invalidRating(Int)
  case invalidName

  public var code: String {
    switch self {
    case .store: "library.store"
    case .record: "library.record"
    case .content: "library.content"
    case .notInLibrary: "library.not_in_library"
    case .shelfNotFound: "library.shelf_not_found"
    case .bookmarkNotFound: "library.bookmark_not_found"
    case .sourceNotFound: "library.source_not_found"
    case .duplicateSource: "library.duplicate_source"
    case .invalidRating: "library.invalid_rating"
    case .invalidName: "library.invalid_name"
    }
  }

  public var errorDescription: String? {
    switch self {
    case .store(let error): error.errorDescription ?? error.code
    case .record(let error): error.errorDescription ?? error.code
    case .content(let error): error.localizedDescription
    case .notInLibrary(let novel): "\(novel) is not in the library."
    case .shelfNotFound(let id): "Shelf \(id.lowercasedString) does not exist."
    case .bookmarkNotFound(let id): "Bookmark \(id.lowercasedString) does not exist."
    case .sourceNotFound(let id): "Source \(id.lowercasedString) does not exist."
    case .duplicateSource(let url): "\(url) is already a source."
    case .invalidRating(let rating): "\(rating) is not a rating from \(ReadingStatusRecord.ratings.lowerBound) to \(ReadingStatusRecord.ratings.upperBound)."
    case .invalidName: "A name needs at least one visible character."
    }
  }

  init(_ error: any Error) {
    switch error {
    case let error as LibraryError: self = error
    case let error as ReaderRecordError: self = .record(error)
    case StoreError.aborted(let inner): self.init(inner)
    case let error as StoreError: self = .store(error)
    default: self = .store(.aborted(error))
    }
  }
}
