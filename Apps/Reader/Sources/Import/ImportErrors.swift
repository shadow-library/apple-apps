import Foundation
import ReaderCore
import ShadowAppShell
import ShadowCore

enum ImportErrors {
  static func presented(_ error: any Error) -> PresentedError {
    switch error {
    case let refusal as ReaderImportError: PresentedError(headline: headline(refusal), detail: refusal.code)
    case let write as ContentWriteError: presented(write)
    case let file as ImportFileError: PresentedError(headline: headline(file), detail: file.code)
    default: PresentedError(error)
    }
  }

  static func presented(_ error: ContentWriteError) -> PresentedError {
    switch error {
    case .store(let store): PresentedError(store)
    case .blob, .record: PresentedError(headline: String(localized: "The novel couldn’t be stored on this device.", table: "Import"), detail: error.code)
    case .previewOutdated:
      PresentedError(
        headline: String(localized: "Your library changed while you were reviewing this file. Open it again to see what it changes now.", table: "Import"),
        detail: error.code)
    case .previewMismatch:
      PresentedError(headline: String(localized: "The review no longer matches the file. Open it again.", table: "Import"), detail: error.code)
    case .chapterIdentityConflict:
      PresentedError(headline: String(localized: "Two chapters in this file would be stored as the same chapter, so it can’t be imported.", table: "Import"), detail: error.code)
    case .invalidPackage:
      PresentedError(headline: String(localized: "This reading copy is damaged and can’t be imported.", table: "Import"), detail: error.code)
    case .importInProgress:
      PresentedError(headline: String(localized: "This novel is already being imported.", table: "Import"), detail: error.code)
    }
  }

  static func headline(_ error: ReaderImportError) -> String {
    switch error {
    case .notAReadingCopy:
      String(localized: "This file isn’t a reading copy of a novel. In Novel Forge, export a reading copy (.shadownovel) and open that.", table: "Import")
    case .newerThanThisApp:
      String(localized: "This reading copy was made by a newer version of Novel Forge. Update Shadow Reader to open it.", table: "Import")
    case .projectArchiveRefused:
      String(
        localized: "This is a Novel Forge project archive, which holds the author’s private notes. Export a reading copy (.shadownovel) from Novel Forge instead.",
        table: "Import")
    case .missingChapter(let number): String(localized: "Chapter \(number) is listed in the file but missing from it.", table: "Import")
    case .hashMismatch(let number): String(localized: "Chapter \(number) doesn’t match the checksum the file records, so the file was changed or damaged.", table: "Import")
    case .tooLarge: String(localized: "This file is larger than a reading copy may be.", table: "Import")
    case .unreadable: String(localized: "This file is damaged or incomplete. Download it or export it again, then open that.", table: "Import")
    case .unsafeEntry: String(localized: "This file is damaged or can’t be read safely.", table: "Import")
    case .textTooLong: String(localized: "This file holds a title or text longer than a reading copy may.", table: "Import")
    }
  }

  static func headline(_ error: ImportFileError) -> String {
    switch error {
    case .unavailable: String(localized: "The file couldn’t be opened. If it’s in iCloud Drive, download it and try again.", table: "Import")
    case .busy: String(localized: "Another file is being imported. Try again when it’s done.", table: "Import")
    }
  }
}
