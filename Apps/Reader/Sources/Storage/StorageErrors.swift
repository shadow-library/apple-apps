import Foundation
import ReaderCore
import ShadowAppShell
import ShadowCore

enum StorageErrors {
  static func presented(_ error: any Error) -> PresentedError {
    switch error {
    case let write as ContentWriteError:
      if case .store(let store) = write { return PresentedError(store) }
      return PresentedError(headline: String(localized: "The download couldn’t be removed.", table: "Storage"), detail: write.code)
    case let read as ContentReadError:
      if case .store(let store) = read { return PresentedError(store) }
      return PresentedError(headline: String(localized: "The sizes of your downloads couldn’t be read.", table: "Storage"), detail: read.code)
    case let index as SearchIndexError:
      if case .store(let store) = index { return PresentedError(store) }
      return PresentedError(headline: String(localized: "The search index couldn’t be cleared.", table: "Storage"), detail: index.code)
    default: return LibraryErrors.presented(error)
    }
  }
}

enum StorageText {
  static func bytes(_ count: Int) -> String {
    Int64(count).formatted(.byteCount(style: .file, spellsOutZero: false))
  }
}
