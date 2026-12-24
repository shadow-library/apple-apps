import FolioCore
import Foundation

nonisolated enum DatabaseErrors {
  static let headline: FolioErrors.Headline = { code in
    switch code {
    case .databaseAbsent: String(localized: "This database is gone.", table: "Database")
    case .databaseLocked: String(localized: "This is locked. Unlock it to change it.", table: "Database")
    case .databaseNameEmpty: String(localized: "Enter a name.", table: "Database")
    case .databaseNameTaken: String(localized: "This name is taken.", table: "Database")
    case .databaseNotARow: String(localized: "This row isn’t in the database anymore.", table: "Database")
    case .databaseComputedField: String(localized: "This value is worked out and can’t be edited.", table: "Database")
    case .databaseInvalidValue: String(localized: "The value doesn’t fit this property.", table: "Database")
    case .databaseUnknownOption: String(localized: "This option is gone.", table: "Database")
    case .databaseInvalidLink: String(localized: "This page can’t be linked here.", table: "Database")
    case .databaseUnsupportedType: String(localized: "A newer version of Shadow Folio made this property.", table: "Database")
    case .databaseLastView: String(localized: "A database keeps at least one view.", table: "Database")
    case .databaseFilterTooDeep: String(localized: "Filters can’t be nested any deeper.", table: "Database")
    case .databasePasteTooLarge: String(localized: "This is too much to paste at once.", table: "Database")
    default: nil
    }
  }
}
