/// Something the files hold that did not come along as it was, or not at all. The app words each kind; `file` and `detail` are the files' own names.
public struct ImportWarning: Hashable, Sendable {
  public enum Kind: String, CaseIterable, Hashable, Sendable {
    // Files left out.
    /// A file that is no content of its own, such as a website's stylesheet or an export's list of contents.
    case skippedFile = "skipped_file"
    /// A hidden file or folder, as the settings of another app are.
    case hiddenFile = "hidden_file"
    /// An entry whose path leads out of the archive, or a link to a place elsewhere.
    case unsafePath = "unsafe_path"
    /// A file in more folders than `ImportLimits.depth`.
    case tooDeep = "too_deep"
    case unreadableFile = "unreadable_file"
    /// A text or table larger than is read at once.
    case fileTooLarge = "file_too_large"
    /// An attachment larger than `ImportLimits.attachmentBytes`, or a picture written into a page's text that is larger than its reader takes; `detail` is its beginning.
    case attachmentTooLarge = "attachment_too_large"
    /// An app's own record of its export names a page whose file is gone.
    case missingPage = "missing_page"
    /// A page that was in so many others that it is beside the one it was in now.
    case movedUp = "moved_up"

    // Parts of a page.
    /// A picture or file a page shows that is not among the files. `detail` is its address.
    case attachmentMissing = "attachment_missing"
    /// A link to a page that is not among the files. `detail` is its address.
    case linkTargetMissing = "link_target_missing"
    /// A picture on the web, which is a link now, since nothing is ever fetched.
    case remotePicture = "remote_picture"
    /// Something for which there is no block, such as a form or a drawing. `detail` names the elements.
    case unsupportedBlock = "unsupported_block"
    /// A page of an export of the app was changed, and what its file has no word for could not be put back in some places: a color, a date, a reusable block. The words are there.
    case detailsLost = "details_lost"
    /// A formula in mathematical notation, kept as code.
    case equationAsCode = "equation_as_code"
    /// A tag whose name is too long. `detail` is the name.
    case tagLeftOut = "tag_left_out"

    // Databases. `detail` is the column's name.
    /// Values that are none of the column's type stand in a text column beside it.
    case valuesAsText = "values_as_text"
    /// The column was a formula or rollup and holds what it had worked out.
    case computedValues = "computed_values"
    /// Values someone changed in an export of the app, in a column that works out its own and goes on doing so, or in a table by which a page only shows a database; `detail` is
    /// the database's title then.
    case changesIgnored = "changes_ignored"
    /// The column links to pages that are not all rows of one imported database.
    case relationAsText = "relation_as_text"
    /// The column has dates such as 3/9/2026 that can be read in two ways. Plan again with `ImportOptions.dayOrder` to have them read.
    case unclearDates = "unclear_dates"
    /// Several rows have the same name and the same values, so which page belongs to which row is a guess.
    case unclearRows = "unclear_rows"
    /// The export does not say how the database was shown: its views, filters and sort orders.
    case viewsNotIncluded = "views_not_included"
    /// The app's own record of its export cannot be read, so formulas, relations and views are missing.
    case recordUnreadable = "record_unreadable"
  }

  public let kind: Kind
  /// The path of the file from the root of what was chosen; a database without a file of its own is named by its title.
  public let file: String
  public let detail: String
  /// How often it happened in the file.
  public let count: Int

  public init(_ kind: Kind, _ file: String, _ detail: String = "", count: Int = 1) {
    self.kind = kind
    self.file = file
    self.detail = detail
    self.count = count
  }
}

/// Warnings while they are gathered, each kind, file and detail once.
struct ImportNotes: Sendable {
  private struct Key: Hashable {
    let kind: ImportWarning.Kind
    let file: String
    let detail: String
  }

  private var counts: [Key: Int] = [:]
  private var order = [Key]()

  mutating func add(_ kind: ImportWarning.Kind, _ file: String, _ detail: String = "", count: Int = 1) {
    let key = Key(kind: kind, file: file, detail: String(detail.prefix(300)))
    if counts[key] == nil { order.append(key) }
    counts[key, default: 0] += count
  }

  mutating func add(_ other: ImportNotes) {
    for warning in other.warnings { add(warning.kind, warning.file, warning.detail, count: warning.count) }
  }

  var warnings: [ImportWarning] { order.map { ImportWarning($0.kind, $0.file, $0.detail, count: counts[$0] ?? 1) } }
}
