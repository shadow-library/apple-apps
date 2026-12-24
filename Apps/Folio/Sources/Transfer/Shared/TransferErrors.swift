import FolioCore
import Foundation
import ShadowAppShell

/// Why something could not be saved, opened or restored, in the owner’s words.
nonisolated enum TransferErrors {
  enum Work {
    case backingUp, exporting, restoring
  }

  @MainActor
  static func presented(_ error: any Error, during work: Work) -> PresentedError {
    if let picked = error as? PickedFileError {
      switch picked {
      case .unavailable:
        return PresentedError(
          headline: String(localized: "The file could not be opened. If it is in iCloud Drive, check your connection and try again.", table: "Transfer"), detail: picked.code)
      case .noSpace: return PresentedError(headline: noSpace, detail: picked.code)
      }
    }
    if let failure = error as? PDFError { return PresentedError(headline: String(localized: "The file could not be written.", table: "Transfer"), detail: failure.code) }
    return FolioErrors.presented(error) { headline(of: $0, during: work) }
  }

  static func headline(of code: FolioError.Code, during work: Work) -> String? {
    switch code {
    case .backupFormat: String(localized: "This isn’t a Shadow Folio backup, or part of the file is missing.", table: "Transfer")
    case .backupOtherFormat:
      String(localized: "This file holds some Shadow Folio pages, not a whole workspace. Choose Import to bring them in.", table: "Transfer")
    case .backupNewer: String(localized: "A newer version of Shadow Folio made this backup. Update the app, then try again.", table: "Transfer")
    case .backupDamaged: String(localized: "This backup is damaged, so it can’t be restored.", table: "Transfer")
    case .backupTooLarge:
      switch work {
      case .restoring: String(localized: "This backup is larger than Shadow Folio can open.", table: "Transfer")
      case .backingUp: String(localized: "Your workspace holds more than one backup can: 4 GB, or 65,000 attachments.", table: "Transfer")
      case .exporting: String(localized: "This is more than one file can hold: 4 GB, or 65,000 attachments. Export it in parts.", table: "Transfer")
      }
    case .backupNotEmpty: String(localized: "Your workspace holds something by now, so the backup can only come in as a copy.", table: "Transfer")
    case .backupNoSpace: noSpace
    case .backupFile:
      switch work {
      case .restoring: String(localized: "The backup could not be read. Check that the file is still there.", table: "Transfer")
      case .backingUp, .exporting: String(localized: "The file could not be written.", table: "Transfer")
      }
    case .exportEmpty: String(localized: "There is nothing here to export.", table: "Transfer")
    case .exportNoDatabase, .notADatabase: String(localized: "There is no database here, and a CSV file holds one. Choose another format.", table: "Transfer")
    case .absent where work == .exporting: String(localized: "This page is in the trash or was deleted.", table: "Transfer")
    default: nil
    }
  }

  private static var noSpace: String { String(localized: "There isn’t enough free space on this device.", table: "Transfer") }

  /// Whether the owner stopped it: work that was asked to stop may end in any error.
  static func isStop(_ error: any Error) -> Bool { Task.isCancelled || error is CancellationError || (error as? FolioError)?.reason == .backupCancelled }
}
