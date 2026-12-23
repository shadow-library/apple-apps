import Foundation
import ReaderCore
import ShadowAppShell
import ShadowCore
import ShadowReading

enum ReaderErrors {
  static func presented(_ error: any Error) -> PresentedError {
    switch error {
    case let read as ContentReadError:
      if case .store(let store) = read { return PresentedError(store) }
      return PresentedError(headline: headline(read), detail: read.code)
    case let markdown as MarkdownError:
      return PresentedError(headline: String(localized: "This chapter’s text couldn’t be read.", table: "Reader"), detail: markdown.code)
    case let library as LibraryError:
      if case .store(let store) = library { return PresentedError(store) }
      return PresentedError(headline: headline(library), detail: library.code)
    case let shadow as any ShadowError:
      return PresentedError(headline: PresentedError.genericHeadline, detail: shadow.code)
    default:
      return PresentedError(error)
    }
  }

  private static func headline(_ error: ContentReadError) -> String {
    switch error {
    case .notOnDevice, .absent: String(localized: "This chapter isn’t on this device.", table: "Reader")
    case .corrupt: String(localized: "This chapter doesn’t match its checksum. Import the novel again to repair it.", table: "Reader")
    case .store, .blob: String(localized: "This chapter’s text couldn’t be read.", table: "Reader")
    }
  }

  private static func headline(_ error: LibraryError) -> String {
    switch error {
    case .notInLibrary: String(localized: "This novel isn’t in your library anymore, so your place isn’t saved.", table: "Reader")
    case .bookmarkNotFound: String(localized: "This bookmark isn’t there anymore.", table: "Reader")
    default: String(localized: "Your place couldn’t be saved.", table: "Reader")
    }
  }
}
