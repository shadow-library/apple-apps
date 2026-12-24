/// What is written out.
public enum ExportScope: Hashable, Sendable {
  /// The pages in the order given. A database among them always comes with its rows; `withSubpages` is about the pages inside pages.
  case pages([PageID], withSubpages: Bool)
  /// A database with its rows and what is in them.
  case database(PageID)
  /// Everything but templates and the trash.
  case workspace
}

public enum ExportFormat: String, CaseIterable, Hashable, Sendable {
  /// A Markdown file for each page and a CSV file for each database, in folders.
  case markdown
  /// A website to open without a server or a network.
  case html
  /// The databases alone, as tables.
  case csv
}

public struct ExportOptions: Hashable, Sendable {
  public var includesAttachments = true
  /// Icons, tags, times, summaries and a row's values beside each page's text and, for Markdown, the records that bring an import back to what was exported.
  public var includesProperties = true
  /// How the CSV format writes numbers, dates and check boxes: for reading, or the same everywhere for another program. The CSV files beside Markdown are always written the
  /// second way.
  public var values = ValueText.Form.display
  /// Keeps spreadsheets from running texts in the CSV format as formulas; see `CSVWriter.Options`.
  public var protectsFormulas = false
  /// The most rows a database shows within a page and in print. The text says how many there are, and the files of the database have them all.
  public var rowLimit = 500

  public init() {}
}

/// The words the core writes into an export, in the owner's language.
public struct ExportWords: Sendable {
  /// What a page without a title is called.
  public var untitled: String
  /// What a workspace without a name is called.
  public var workspace: String
  /// Stands over a list of pages, and names a file that holds several.
  public var pages: String
  /// The column of a database's titles.
  public var name: String
  public var tags: String
  public var created: String
  public var edited: String
  public var yes: String
  public var no: String
  /// Such as "500 of 1,200 rows are shown."
  public var rows: @Sendable (_ shown: Int, _ total: Int) -> String

  public init(
    untitled: String, workspace: String, pages: String, name: String, tags: String, created: String, edited: String, yes: String, no: String,
    rows: @escaping @Sendable (_ shown: Int, _ total: Int) -> String
  ) {
    self.untitled = untitled
    self.workspace = workspace
    self.pages = pages
    self.name = name
    self.tags = tags
    self.created = created
    self.edited = edited
    self.yes = yes
    self.no = no
    self.rows = rows
  }

  func title(_ title: String) -> String { title.allSatisfy(\.isWhitespace) ? untitled : title }
}

/// How far an export is, counted within its stage.
public struct ExportProgress: Hashable, Sendable {
  public enum Stage: Hashable, Sendable {
    case reading
    case attachments
    case writing
  }

  public let stage: Stage
  public let completed: Int
  public let total: Int

  public init(_ stage: Stage, _ completed: Int, of total: Int) {
    self.stage = stage
    self.completed = completed
    self.total = total
  }

  public var fraction: Double { total > 0 ? min(Double(completed) / Double(total), 1) : 1 }
}

public typealias ExportProgressHandler = @Sendable (ExportProgress) -> Void

extension FolioError.Code {
  /// There is no page in what was asked for.
  public static let exportEmpty: Self = "folio.export.empty"
  /// The CSV format writes databases, and there is none.
  public static let exportNoDatabase: Self = "folio.export.no_database"
}

extension FolioError {
  static let exportEmpty = FolioError(.exportEmpty, "There is no page to export.")
  static let exportNoDatabase = FolioError(.exportNoDatabase, "There is no database to write as a table.")
}
