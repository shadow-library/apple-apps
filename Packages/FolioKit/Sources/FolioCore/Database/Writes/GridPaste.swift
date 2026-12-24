import Foundation
import ShadowCore
import ShadowStore

/// The cells a grid is pasted into: the first one with the rows below and the columns beside it, as a view shows them. Rows the grid needs beyond the last are added.
public struct GridTarget: Sendable, Equatable {
  public static let maximumCells = 20_000

  public var database: PageID
  public var rows: [PageID]
  public var fields: [FieldKey]
  /// New rows start with what the view's filter and the group ask for.
  public var view: ViewID?
  public var group: RowGroup.Key?

  public init(_ database: PageID, rows: [PageID] = [], fields: [FieldKey], in view: ViewID? = nil, group: RowGroup.Key? = nil) {
    self.database = database
    self.rows = rows
    self.fields = fields
    self.view = view
    self.group = group
  }

  /// From one cell on; without a row the grid becomes new rows. Nil when the view does not show the cell.
  public init?(_ snapshot: DatabaseSnapshot, from row: PageID? = nil, _ field: FieldKey, in group: RowGroup.Key? = nil) {
    let shown = group.map { key in snapshot.groups.first { $0.key == key }?.rows ?? [] } ?? snapshot.rows
    let fields = snapshot.columns.map(\.key)
    guard let column = fields.firstIndex(of: field) else { return nil }
    var rows = [PageID]()
    if let row {
      guard let start = shown.firstIndex(where: { $0.id == row }) else { return nil }
      rows = shown[start...].map(\.id)
    }
    self.init(snapshot.database, rows: rows, fields: Array(fields[column...]), in: snapshot.view.id, group: group)
  }
}

/// A cell as it was copied: its words, and what it holds where words can be read in more than one way, as with two pages of one title or an option with a comma in
/// its name.
public struct GridCell: Hashable, Sendable {
  public var text: String
  /// Options, pages or tags; empty for anything else, which its words say.
  public var value: ComputedValue

  public init(_ text: String = "", _ value: ComputedValue = .empty) {
    self.text = text
    self.value = value
  }

  public init(_ field: DatabaseField, of row: DatabaseRow, as text: ValueText) {
    let value = row[field.key]
    switch value {
    case .options, .pages, .tags: self.init(text.string(for: value, in: field), value)
    default: self.init(field.key == .title ? row.title : text.string(for: value, in: field))
    }
  }

  var isBlank: Bool { value == .empty && text.allSatisfy(\.isWhitespace) }
}

public struct GridPaste: Sendable, Equatable {
  public struct Position: Hashable, Sendable {
    public let row: Int
    public let column: Int
  }

  public let patch: RowPatch
  public let added: [PageID]
  /// The cells of the grid whose words do not fit their column, or whose row is locked. They were left as they are.
  public let skipped: [Position]
  /// The cells that hold what only a newer build can read. A paste or a clear covers many at once, so it leaves them as they are.
  public let kept: [Position]
}

/// The cells a paste left alone, by why it did.
private struct GridLeft {
  var skipped = [GridPaste.Position]()
  var kept = [GridPaste.Position]()

  mutating func note(_ outcome: CellPaste, _ position: GridPaste.Position) {
    switch outcome {
    case .written: break
    case .skipped: skipped.append(position)
    case .kept: kept.append(position)
    }
  }
}

private enum CellPaste { case written, skipped, kept }

extension DatabaseWrites {
  /// Writes a grid of texts, each read as `setText` reads it. An empty text empties its cell, one over a column that is worked out is passed over, and what reaches
  /// beyond the last column is left off. Undoing the patch takes the added rows away too.
  @discardableResult
  public func paste(_ grid: [[String]], into target: GridTarget, locale: Locale) async throws(FolioError) -> GridPaste {
    try await paste(grid.map { row in row.map { GridCell($0) } }, into: target, locale: locale)
  }

  /// Writes copied cells. No rows are added for blank ones at the end.
  @discardableResult
  public func paste(_ cells: [[GridCell]], into target: GridTarget, locale: Locale) async throws(FolioError) -> GridPaste {
    let kept = cells.lastIndex { !$0.allSatisfy(\.isBlank) }.map { $0 + 1 } ?? 0
    let grid = Array(cells.prefix(max(kept, target.rows.count)))
    guard grid.reduce(0, { $0 + min($1.count, target.fields.count) }) <= GridTarget.maximumCells, grid.count <= GridTarget.maximumCells else {
      throw FolioError(.databasePasteTooLarge, "A paste writes at most \(GridTarget.maximumCells) cells.")
    }
    let (result, patch) = try await editRows { writer, transaction in
      let editing = writer.editing
      _ = try editing.database(target.database)
      let shape = try writer.shape(of: target.database)
      let count = max(grid.count - target.rows.count, 0)
      var added = [PageID]()
      if count > 0 {
        let presets = try RowPresets(try target.view.flatMap { try editing.reads.view($0) }, group: target.group, shape: shape, moment: editing.moment, in: editing.reads)
        let plan = RankPlan(inserting: count, target.rows.last.map { .after($0) } ?? .last, in: try editing.ranks(ofRowsIn: target.database))
        for (id, rank) in plan.shifted { try writer.setRank(rank, of: id, &transaction) }
        let titles = target.fields.firstIndex(of: .title)
        for (rank, cells) in zip(plan.inserted, grid.suffix(count)) {
          let title = titles.flatMap { cells.indices.contains($0) ? cells[$0].text : nil } ?? ""
          let row = try writer.addRow(title, at: rank, to: target.database, &transaction)
          try writer.apply(presets, to: row, &transaction)
          added.append(row)
        }
      }
      let columns = target.writable(in: shape)
      var left = GridLeft()
      for (position, (row, cells)) in zip(target.rows + added, grid).enumerated() {
        for (column, cell) in cells.prefix(columns.count).enumerated() where columns[column] {
          // A new row keeps what it started with where the grid says nothing.
          if position >= target.rows.count, cell.isBlank { continue }
          left.note(try writer.paste(cell, into: target.fields[column], of: row, locale: locale, &transaction), GridPaste.Position(row: position, column: column))
        }
      }
      return (added, left)
    }
    return GridPaste(patch: patch, added: result.0, skipped: result.1.skipped, kept: result.1.kept)
  }

  /// Writes one copied cell into all cells of a target, however many they are; without words it empties them. What a paste passes over this does too.
  @discardableResult
  public func fill(_ target: GridTarget, with cell: GridCell = GridCell(), locale: Locale) async throws(FolioError) -> GridPaste {
    let (left, patch) = try await editRows { writer, transaction in
      _ = try writer.editing.database(target.database)
      let columns = target.writable(in: try writer.shape(of: target.database))
      var left = GridLeft()
      for (position, row) in target.rows.enumerated() {
        for (column, field) in target.fields.enumerated() where columns[column] {
          left.note(try writer.paste(cell, into: field, of: row, locale: locale, &transaction), GridPaste.Position(row: position, column: column))
        }
      }
      return left
    }
    return GridPaste(patch: patch, added: [], skipped: left.skipped, kept: left.kept)
  }
}

extension GridTarget {
  /// Whether each of the fields takes values.
  fileprivate func writable(in shape: DatabaseShape) -> [Bool] {
    fields.map { field in
      switch field {
      case .title, .tags: true
      case .created, .edited, .unknown: false
      case .property(let id): shape[id]?.type.known?.isComputed == false
      }
    }
  }
}

extension CellWriter {
  /// Leaves the cell as it is when its words do not fit, the row is locked or its value is a newer build's.
  fileprivate mutating func paste(
    _ cell: GridCell, into field: FieldKey, of row: PageID, locale: Locale, _ transaction: inout WriteTransaction
  ) throws(FolioError) -> CellPaste {
    if case .property(let id) = field, case .unknown? = try stored(id, in: row, transaction) { return .kept }
    do throws(FolioError) {
      return try setCell(cell, of: field, in: row, locale: locale, &transaction) ? .written : .skipped
    } catch {
      guard error.reason == .databaseLocked else { throw error }
      return .skipped
    }
  }
}

extension DatabaseSnapshot {
  /// Cells as rows of texts, for the clipboard. In `ValueText.Form.data` they give the same values when pasted back with the locale `en_US_POSIX`.
  public func grid(of rows: [PageID]? = nil, fields: [FieldKey]? = nil, as text: ValueText) -> [[String]] {
    cells(of: rows, fields: fields, as: text).map { $0.map(\.text) }
  }

  /// The same cells with what they hold, to be pasted back exactly.
  public func cells(of rows: [PageID]? = nil, fields: [FieldKey]? = nil, as text: ValueText) -> [[GridCell]] {
    let shown = fields.map { keys in keys.compactMap(field) } ?? columns
    let wanted = rows.map(Set.init)
    return self.rows.filter { wanted?.contains($0.id) ?? true }.map { row in shown.map { GridCell($0, of: row, as: text) } }
  }

  /// The field a timeline's bars end by; nil where the date's own range says it.
  public var endField: FieldKey? { view.options.endField.flatMap { field($0)?.key } }
}
