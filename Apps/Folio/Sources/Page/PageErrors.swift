import FolioCore
import Foundation

nonisolated enum PageErrors {
  static let headline: FolioErrors.Headline = { code in
    switch code {
    case .pageLocked: String(localized: "This page is locked. Unlock it to change it.", table: "Page")
    case .pageInTrash: String(localized: "This page is in the trash.", table: "Page")
    case .pageNotInTrash: String(localized: "This page isn’t in the trash anymore.", table: "Page")
    case .targetAbsent, .targetInTrash: String(localized: "The place it should go to is gone or in the trash.", table: "Page")
    case .unreadablePicture: String(localized: "This picture can’t be read.", table: "Page")
    default: nil
    }
  }

  /// For a change of another page than the one on screen.
  static let linking: FolioErrors.Headline = { code in
    switch code {
    case .pageLocked: String(localized: "The page with the mention is locked. Unlock it to add the link.", table: "Page")
    default: headline(code)
    }
  }
}
