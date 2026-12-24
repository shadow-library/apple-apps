extension FolioError.Code {
  /// The page is locked; its title, body and place stay as they are until it is unlocked.
  public static let pageLocked: Self = "folio.page.locked"
  public static let pageInTrash: Self = "folio.page.in_trash"
  public static let pageNotInTrash: Self = "folio.page.not_in_trash"
  public static let moveIntoItself: Self = "folio.page.into_itself"
  /// The page to put something into is gone.
  public static let targetAbsent: Self = "folio.page.target_absent"
  public static let targetInTrash: Self = "folio.page.target_in_trash"
  /// Folders live at the top of the workspace or in another folder.
  public static let folderPlace: Self = "folio.page.folder_place"
  /// Only a page becomes a database's row; a folder or a database does not.
  public static let rowVariant: Self = "folio.page.row_variant"
  /// A link needs a page with a body, which the workspace, a folder and a database do not have.
  public static let noBody: Self = "folio.page.no_body"
  /// A template's own page is made, moved and deleted with its template.
  public static let templatePage: Self = "folio.page.template_page"
  public static let notADatabase: Self = "folio.page.not_a_database"
  public static let tagNameEmpty: Self = "folio.tag.name_empty"
  public static let tagNameLong: Self = "folio.tag.name_long"
  public static let tagNameTaken: Self = "folio.tag.name_taken"
}

extension FolioError {
  static func page(_ code: Code, _ id: PageID) -> FolioError { FolioError(code, "The page \(id) does not allow this: \(code.rawValue).") }
}
