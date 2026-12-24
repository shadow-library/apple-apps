import FolioCore
import Foundation

nonisolated enum ImportErrors {
  static let headline: FolioErrors.Headline = { code in
    switch code {
    case .importUnreadable:
      String(
        localized:
          "This file can’t be opened. It may be damaged, protected with a password or of a kind Shadow Folio doesn’t read. If it is an archive, unpack it and choose its folder.",
        table: "Import")
    case .importTooLarge: String(localized: "This is more than one import can take. Import it in parts.", table: "Import")
    case .importNative, .backupOtherFormat: String(localized: "This file holds something else than its name says.", table: "Import")
    case .importOutdated: String(localized: "The files changed or went away before they were imported. Choose them again.", table: "Import")
    case .importNoSpace, .backupNoSpace: String(localized: "There isn’t enough free space on this device.", table: "Import")
    case .importFile, .backupFile: String(localized: "The files could not be read or unpacked.", table: "Import")
    case .importCancelled, .backupCancelled: String(localized: "It was stopped before it was done.", table: "Import")
    case .backupFormat, .backupDamaged: String(localized: "This file is damaged and can’t be read.", table: "Import")
    case .backupNewer: String(localized: "A newer version of Shadow Folio made this file. Update the app to open it.", table: "Import")
    case .backupTooLarge: String(localized: "This file is larger than Shadow Folio can read.", table: "Import")
    case .importUnguarded:
      String(localized: "Your workspace could not be backed up first, so nothing was imported. Check that this device has free space.", table: "Import")
    case .absent, .targetAbsent, .targetInTrash: String(localized: "The page you chose to import into isn’t there anymore. Choose another location.", table: "Import")
    case .pageLocked, .templatePageLocked: String(localized: "The page you chose to import into is locked. Unlock it or choose another location.", table: "Import")
    default: nil
    }
  }

  static func isCancellation(_ error: any Error) -> Bool {
    if error is CancellationError { return true }
    guard let error = error as? FolioError else { return false }
    return error.reason == .importCancelled || error.reason == .backupCancelled
  }
}
