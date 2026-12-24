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

public struct GridPaste: Sendable, Equatable {
  public struct Position: Hashable, Sendable {
    public let row: Int
    public let column: Int
  }

  public let patch: RowPatch
  public let added: [PageID]
  /// The cells of the grid whose words do not fit their column, or whose row is locked. They were left as they are.
  public let skipped: [Position]
}

extension DatabaseWrites {
  /// Writes a grid of texts, each read as `setText` reads it. An empty text empties its cell, one over a column that is worked out is passed over, and what reaches
  /// beyond the last column is left off. Undoing the patch takes the added rows away too.
  @discardableResult
  public func paste(_ grid: [[String]], into target: GridTarget, locale: Locale) async throws(FolioError) -> GridPaste {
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
        for (rank, texts) in zip(plan.inserted, grid.suffix(count)) {
          let title = titles.flatMap { texts.indices.contains($0) ? texts[$0] : nil } ?? ""
          let row = try writer.addRow(title, at: rank, to: target.database, &transaction)
          try writer.apply(presets, to: row, &transaction)
          added.append(row)
        }
      }
      let columns = target.fields.map { field in
        switch field {
        case .title, .tags: true
        case .created, .edited, .unknown: false
        case .property(let id): shape[id]?.type.known?.isComputed == false
        }
      }
      var skipped = [GridPaste.Position]()
      for (position, (row, texts)) in zip(target.rows + added, grid).enumerated() {
        for (column, text) in texts.prefix(columns.count).enumerated() where columns[column] {
          do throws(FolioError) {
            // A new row keeps what it started with where the grid says nothing.
            if position >= target.rows.count, text.allSatisfy(\.isWhitespace) { continue }
            if try writer.setText(text, of: target.fields[column], in: row, locale: locale, &transaction) { continue }
          } catch {
            guard error.reason == .databaseLocked else { throw error }
          }
          skipped.append(GridPaste.Position(row: position, column: column))
        }
      }
      return (added, skipped)
    }
    return GridPaste(patch: patch, added: result.0, skipped: result.1)
  }
}

extension DatabaseSnapshot {
  /// Cells as rows of texts, for the clipboard. In `ValueText.Form.data` they give the same values when pasted back with the locale `en_US_POSIX`.
  public func grid(of rows: [PageID]? = nil, fields: [FieldKey]? = nil, as text: ValueText) -> [[String]] {
    let shown = fields.map { keys in keys.compactMap(field) } ?? columns
    let wanted = rows.map(Set.init)
    return self.rows.filter { wanted?.contains($0.id) ?? true }.map { row in
      shown.map { $0.key == .title ? row.title : text.string(for: row[$0.key], in: $0) }
    }
  }

  /// The field a timeline's bars end by; nil where the date's own range says it.
  public var endField: FieldKey? { view.options.endField.flatMap { field($0)?.key } }
}
