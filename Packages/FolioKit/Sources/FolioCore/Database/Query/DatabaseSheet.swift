import ShadowCore

struct SheetRow: Sendable {
  let id: PageID
  let title: String
  let icon: PageIcon?
  let cover: PageCover?
  let createdAt: Int64
  let editedAt: Int64
  let isTrashed: Bool
}

/// The rows of one database as far as a read needs them, column by column. A column that is worked out has nil where that is still to be done.
final class DatabaseSheet {
  /// Where a column's values come from.
  enum Source {
    case title
    case created
    case edited
    case tags
    case cells(PropertyRecord)
    /// The rows whose cells in `near` name this row.
    case farSide(near: PropertyRecord)
    case fixed(ComputedValue)
    case formula(any CompiledFormula, reads: [(field: FieldKey, slot: Int)])
    case rollup(relation: Int, sheet: Int, field: Int, RollupFunction)

    var isWorkedOut: Bool {
      switch self {
      case .formula, .rollup: true
      default: false
      }
    }
  }

  let shape: DatabaseShape
  private(set) var rows: [SheetRow] = []
  private(set) var index: [PageID: Int] = [:]
  private(set) var slots: [FieldKey: Int] = [:]
  var sources: [Source] = []
  var values: [[ComputedValue?]] = []
  /// Whether every row is loaded, so that a missing one is known not to exist.
  var isComplete = false
  /// Rows asked for by id, found or not.
  var asked = Set<PageID>()
  /// Rows wanted even from the trash.
  var trashed = Set<PageID>()

  init(_ shape: DatabaseShape) {
    self.shape = shape
  }

  /// The column of a field, and whether it was added just now.
  func slot(of field: FieldKey) -> (slot: Int, isNew: Bool) {
    if let slot = slots[field] { return (slot, false) }
    slots[field] = sources.count
    sources.append(.fixed(.empty))
    values.append([])
    return (sources.count - 1, true)
  }

  func removeRows() {
    rows = []
    index = [:]
    for slot in values.indices { values[slot] = [] }
  }

  func append(_ added: [SheetRow]) {
    for row in added {
      index[row.id] = rows.count
      rows.append(row)
    }
  }
}
