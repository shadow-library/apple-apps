import FolioCore
import Foundation

nonisolated enum LibraryErrors {
  static let headline: FolioErrors.Headline = { code in
    switch code {
    case .pageLocked: String(localized: "This page is locked. Unlock it to change it.", table: "Workspace")
    case .pageInTrash: String(localized: "This page is in the trash. Restore it first.", table: "Workspace")
    case .pageNotInTrash: String(localized: "This page was restored in the meantime, so it was not deleted.", table: "Workspace")
    case .moveIntoItself: String(localized: "A page can’t go into itself or into a page inside it.", table: "Workspace")
    case .targetAbsent: String(localized: "The page to put it in is gone.", table: "Workspace")
    case .targetInTrash: String(localized: "The page to put it in is in the trash.", table: "Workspace")
    case .folderPlace: String(localized: "Folders go at the top of the workspace or into other folders.", table: "Workspace")
    case .rowVariant: String(localized: "Only pages can be rows of a database.", table: "Workspace")
    case .tagNameEmpty: String(localized: "A tag needs a name.", table: "Workspace")
    case .tagNameLong: String(localized: "A tag’s name can have up to 100 characters.", table: "Workspace")
    case .tagNameTaken: String(localized: "Another tag has this name.", table: "Workspace")
    default: nil
    }
  }
}
