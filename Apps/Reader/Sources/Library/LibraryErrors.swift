import Foundation
import ReaderCore
import ShadowAppShell
import ShadowCore

enum LibraryErrors {
  static func presented(_ error: any Error) -> PresentedError {
    switch error {
    case let library as LibraryError: return presented(library)
    case let read as ContentReadError:
      if case .store(let store) = read { return PresentedError(store) }
      return PresentedError(headline: String(localized: "This novel’s text couldn’t be read on this device.", table: "Library"), detail: read.code)
    case let write as ContentWriteError:
      if case .store(let store) = write { return PresentedError(store) }
      return PresentedError(headline: String(localized: "This novel’s download couldn’t be changed.", table: "Library"), detail: write.code)
    case let search as SearchIndexError:
      if case .store(let store) = search { return PresentedError(store) }
      return PresentedError(headline: String(localized: "Your library couldn’t be searched.", table: "Library"), detail: search.code)
    case let shadow as any ShadowError: return PresentedError(headline: PresentedError.genericHeadline, detail: shadow.code)
    default: return PresentedError(error)
    }
  }

  static func presented(_ error: LibraryError) -> PresentedError {
    if case .store(let store) = error { return PresentedError(store) }
    return PresentedError(headline: headline(error), detail: error.code)
  }

  static func headline(_ error: LibraryError) -> String {
    switch error {
    case .notInLibrary: String(localized: "This novel isn’t in your library anymore. It may have been removed on another device.", table: "Library")
    case .shelfNotFound: String(localized: "This shelf isn’t there anymore. It may have been deleted on another device.", table: "Library")
    case .bookmarkNotFound: String(localized: "This bookmark isn’t there anymore.", table: "Library")
    case .invalidName: String(localized: "A shelf needs a name.", table: "Library")
    case .invalidRating: String(localized: "A rating is one to five stars.", table: "Library")
    case .store, .record, .content, .sourceNotFound, .duplicateSource: String(localized: "Your library couldn’t be read or saved.", table: "Library")
    }
  }
}
