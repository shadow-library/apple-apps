import ShadowCore

/// One value to write into one row. For the title the value is text.
public struct CellEdit: Hashable, Sendable {
  public var row: PageID
  public var field: FieldKey
  /// Nil empties the cell.
  public var value: CellValue?

  public init(_ row: PageID, _ field: FieldKey, _ value: CellValue?) {
    self.row = row
    self.field = field
    self.value = value
  }
}

/// What a write changed in rows, both sides of a relation included, kept for undo: `DatabaseWrites.undo` puts a value back only where nothing changed it since,
/// and returns the patch that redoes it.
public struct RowPatch: Sendable, Equatable {
  enum Change: Sendable, Equatable {
    case cell(PropertyID, before: CellValue?, after: CellValue?)
    case title(before: String, after: String)
    case tag(TagID, added: Bool)
    case rank(before: Rank, after: Rank)
    /// A new row counts as one brought back from the trash, which undoing puts it into.
    case trash(before: Int64?, after: Int64?)

    /// Whether it changes what the row says, and so when it was edited.
    var isEdit: Bool {
      switch self {
      case .cell, .title, .tag: true
      case .rank, .trash: false
      }
    }
  }

  struct Entry: Sendable, Equatable {
    let row: PageID
    let change: Change
  }

  var entries: [Entry] = []

  public init() {}

  /// For rows just made in another way than by a patch, such as from a template: undoing it puts them into the trash.
  public init(added rows: [PageID], at millis: Int64) {
    entries = rows.map { Entry(row: $0, change: .trash(before: millis, after: nil)) }
  }

  public var isEmpty: Bool { entries.isEmpty }
  public var rows: Set<PageID> { Set(entries.map(\.row)) }
}
