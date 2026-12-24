import FolioCore
import Foundation

nonisolated enum HistoryErrors {
  static let headline: FolioErrors.Headline = { code in
    switch code {
    case .versionNotHere: String(localized: "This version is not on this device yet. Connect to the internet, let the workspace sync and try again.", table: "History")
    case .versionUnreadable: String(localized: "This version is damaged and can’t be read.", table: "History")
    case .versionNewer: String(localized: "A newer version of Shadow Folio made this version. Update the app to open it.", table: "History")
    case .versionTooLarge: String(localized: "This page is too large to keep a version of.", table: "History")
    case .versionNameEmpty: String(localized: "Enter a name.", table: "History")
    case .pageLocked: String(localized: "This page is locked. Unlock it to change it.", table: "History")
    case .pageBusy: String(localized: "The page kept changing meanwhile. Try again in a moment.", table: "History")
    default: nil
    }
  }
}
