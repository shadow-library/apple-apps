import Foundation
import NovelForgeCore
import ShadowAppShell
import ShadowCore

enum ExportErrors {
  static func presented(_ error: any Error) -> PresentedError {
    switch error {
    case let export as ExportError: presented(export)
    case let project as ProjectArchiveError: presented(project)
    default: PresentedError(error)
    }
  }

  static func presented(_ error: ProjectArchiveError) -> PresentedError {
    if case .store(let store) = error { return PresentedError(store) }
    return PresentedError(headline: headline(code: error.code) ?? generic, detail: error.code)
  }

  static func presented(_ error: ExportError) -> PresentedError {
    if case .store(let store) = error { return PresentedError(store) }
    return PresentedError(headline: headline(code: error.code) ?? generic, detail: error.code)
  }

  static func headline(code: String) -> String? {
    switch code {
    case "PRJ_001": String(localized: "This novel isn’t there any more.", table: "Export")
    case "EXP_001": String(localized: "There is nothing to export yet. Write or import a chapter first.", table: "Export")
    case "export.unreadable_chapters": String(localized: "Some final chapters are stored in a form this version can’t read, so the export would leave them out.", table: "Export")
    case "export.archive_too_many_entries": String(localized: "This novel has too many chapters for one package.", table: "Export")
    case "export.archive_entry_too_large", "export.archive_too_large": String(localized: "This novel is too large for one package.", table: "Export")
    case "export.archive_name_invalid", "export.archive_duplicate_name": String(localized: "The package couldn’t be named. Rename the novel and try again.", table: "Export")
    case "project_archive.novel_not_found": String(localized: "This novel isn’t there any more.", table: "Export")
    case "project_archive.not_an_archive": String(localized: "That file isn’t a Novel Forge project.", table: "Export")
    case "project_archive.newer_version", "project_archive.newer_records":
      String(localized: "That project was saved by a newer version of Novel Forge. Update the app to import it.", table: "Export")
    case "project_archive.novel_already_here": String(localized: "This project is already in your library.", table: "Export")
    case "project_archive.novel_deleted_here":
      String(localized: "This project was deleted from this library, so it can’t be imported here again.", table: "Export")
    case "project_archive.too_large", "zip_archive.too_large": String(localized: "That project is larger than an import takes.", table: "Export")
    case "project_archive.malformed", "zip_archive.damaged", "zip_archive.unreadable", "zip_archive.unsupported", "project_archive.unreadable":
      String(localized: "That file is damaged or isn’t a project this version can read.", table: "Export")
    default: nil
    }
  }

  static var generic: String { String(localized: "Something went wrong.", table: "Export") }
}
