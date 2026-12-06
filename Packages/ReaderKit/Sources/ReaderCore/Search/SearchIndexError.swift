import Foundation
import ShadowCore
import ShadowStore

public enum SearchIndexError: ShadowError {
  case emptyQuery
  case store(StoreError)
  case content(ContentReadError)
  case digestMismatch(ChapterID)
  case paragraphMismatch(ChapterID)
  case cancelled

  public var code: String {
    switch self {
    case .emptyQuery: "reader_search.empty_query"
    case .store(let error): error.code
    case .content(let error): error.code
    case .digestMismatch: "reader_search.digest_mismatch"
    case .paragraphMismatch: "reader_search.paragraph_mismatch"
    case .cancelled: "reader_search.cancelled"
    }
  }

  public var errorDescription: String? {
    switch self {
    case .emptyQuery: "Type something to search for."
    case .store(let error): error.errorDescription
    case .content(let error): error.errorDescription
    case .digestMismatch(let chapter): "The text given for chapter \(chapter) does not match its checksum."
    case .paragraphMismatch(let chapter): "The paragraphs of chapter \(chapter) do not match the reader's."
    case .cancelled: "The search index update was cancelled."
    }
  }
}
