import ShadowStore

extension FolioError.Code {
  /// The page is gone or is no database.
  public static let databaseAbsent: Self = "folio.database.absent"
  /// The database, or the row whose values were to change, is locked.
  public static let databaseLocked: Self = "folio.database.locked"
  public static let databaseNameEmpty: Self = "folio.database.name_empty"
  /// Another property of the database, or option of the property, has the name.
  public static let databaseNameTaken: Self = "folio.database.name_taken"
  /// A page that is gone or belongs to no database, or to another one than its neighbors in the same change.
  public static let databaseNotARow: Self = "folio.database.not_a_row"
  /// The field is worked out or kept by itself, so it takes no value.
  public static let databaseComputedField: Self = "folio.database.computed_field"
  /// The value says nothing in the property's type, such as words for a number.
  public static let databaseInvalidValue: Self = "folio.database.invalid_value"
  /// The option is gone or belongs to another property, or the property has no options.
  public static let databaseUnknownOption: Self = "folio.database.unknown_option"
  /// The page is no row of the database the relation points to.
  public static let databaseInvalidLink: Self = "folio.database.invalid_link"
  /// The property has a type of a newer version of the app.
  public static let databaseUnsupportedType: Self = "folio.database.unsupported_type"
  public static let databaseLastView: Self = "folio.database.last_view"
  /// Groups inside groups, more than `FilterNode.maximumDepth` deep.
  public static let databaseFilterTooDeep: Self = "folio.database.filter_too_deep"
  /// More than `GridTarget.maximumCells` cells at once.
  public static let databasePasteTooLarge: Self = "folio.database.paste_too_large"
}

extension FolioError {
  static func notARow(_ page: PageID) -> FolioError { FolioError(.databaseNotARow, "\(page) is no row of the database.") }
  static func invalidValue(_ property: PropertyRecord) -> FolioError {
    FolioError(.databaseInvalidValue, "The value does not fit a property of type \(property.type.rawValue).")
  }
  static func computedField(_ field: FieldKey) -> FolioError { FolioError(.databaseComputedField, "\(field.text) takes no value of its own.") }
  static func unknownOption(_ property: PropertyID) -> FolioError { FolioError(.databaseUnknownOption, "\(property) has no such option.") }
}
