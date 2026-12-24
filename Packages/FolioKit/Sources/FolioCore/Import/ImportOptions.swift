/// What an import needs to know from the app. The words name what the files have no name for; pass them in the owner's language.
public struct ImportOptions: Hashable, Sendable {
  public struct Words: Hashable, Sendable {
    /// The page that collects files no page shows.
    public var files: String
    /// A page of nothing but pictures that were chosen one by one.
    public var pictures: String
    /// A picture that was part of a page's text and has no name; a number follows it.
    public var picture: String
    /// A database without a title.
    public var database: String
    /// The one view a database starts with.
    public var view: String
    /// A column without a name; a number follows it.
    public var column: String
    /// Stands in parentheses after a column's name, for the text column that keeps the values that did not fit.
    public var asText: String

    public init(
      files: String = "Files", pictures: String = "Pictures", picture: String = "Picture", database: String = "Database", view: String = "Table", column: String = "Column",
      asText: String = "text"
    ) {
      self.files = files
      self.pictures = pictures
      self.picture = picture
      self.database = database
      self.view = view
      self.column = column
      self.asText = asText
    }
  }

  public var words: Words
  /// How to read `3/9/2026` where nothing in the column says so. Nil keeps such a column as text, with the warning `unclearDates`.
  public var dayOrder: ColumnTypeGuesser.DayOrder?
  /// Whether the first row of a table holds the names of its columns. Nil finds out.
  public var hasHeaderRow: Bool?
  public var limits: ImportLimits

  public init(words: Words = Words(), dayOrder: ColumnTypeGuesser.DayOrder? = nil, hasHeaderRow: Bool? = nil, limits: ImportLimits = ImportLimits()) {
    self.words = words
    self.dayOrder = dayOrder
    self.hasHeaderRow = hasHeaderRow
    self.limits = limits
  }
}
