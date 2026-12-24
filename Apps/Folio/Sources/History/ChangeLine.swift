import FolioCore
import Foundation

/// One line of the list of changes: what a block, a caption or a cell said and says.
nonisolated struct ChangeLine: Identifiable, Equatable {
  enum Mark: Hashable {
    case same, added, removed, changed, moved

    init(_ kind: TreeDiff.Change.Kind) {
      self =
        switch kind {
        case .same: .same
        case .added: .added
        case .removed: .removed
        case .changed: .changed
        case .moved: .moved
        }
    }

    var title: String? {
      switch self {
      case .same: nil
      case .added: String(localized: "Added", table: "History")
      case .removed: String(localized: "Removed", table: "History")
      case .changed: String(localized: "Changed", table: "History")
      case .moved: String(localized: "Moved", table: "History")
      }
    }

    var systemImage: String? {
      switch self {
      case .same: nil
      case .added: "plus"
      case .removed: "minus"
      case .changed: "pencil"
      case .moved: "arrow.up.arrow.down"
      }
    }
  }

  let id: String
  let mark: Mark
  var depth = 0
  /// Set for what is no line of text: an image, a property.
  var title: String?
  var pieces: [DiffPiece] = []
  var type: BlockType?
  /// What else happened to it, in words.
  var notes: [String] = []

  var spoken: String {
    let kind = mark.title.map { title in type.map { "\(title), \(HistoryWords.name(of: $0))" } ?? title }
    return ([kind, title] + [pieces.isEmpty ? nil : DiffText.spoken(pieces)] + notes).compactMap(\.self).joined(separator: ". ")
  }
}

nonisolated extension ChangeLine {
  private static let deepest = 6

  /// The lines of one block. `columns` are the ids of the table it is a row of, in their order.
  static func lines(of change: TreeDiff.Change, columns: [String] = []) -> [ChangeLine] {
    guard let block = change.after ?? change.before else { return [] }
    let type = block.type.known
    let mark = Mark(change.kind)
    var line = ChangeLine(id: change.id.text, mark: mark, depth: min(change.depth, deepest), type: type, notes: notes(on: change))
    if type?.hasText ?? !block.text.isEmpty {
      line.pieces = change.text.pieces
    } else if type == .tableRow {
      line.pieces = cells(of: change, columns: columns)
    } else {
      line.title = HistoryWords.name(of: type)
      line.pieces = change.caption.pieces
    }
    return line.pieces.isEmpty && line.title == nil && mark == .same ? [] : [line]
  }

  /// A row as one line, its cells in the table's order with a bar between them.
  private static func cells(of change: TreeDiff.Change, columns: [String]) -> [DiffPiece] {
    let block = change.after ?? change.before
    let held = Set((change.before?.attributes.cells ?? [:]).keys).union((change.after?.attributes.cells ?? [:]).keys)
    let order = columns.filter(held.contains) + held.subtracting(columns).sorted()
    let whole: DiffPiece.Change =
      switch change.kind {
      case .added: .added
      case .removed: .removed
      case .same, .changed, .moved: .same
      }
    var pieces = [DiffPiece]()
    for column in order {
      let cell = change.cells[column]?.pieces ?? block?.attributes.cells[column].map { [DiffPiece(change: whole, text: $0)] } ?? []
      guard cell.contains(where: { !$0.text.isEmpty }) else { continue }
      if !pieces.isEmpty { pieces.append(DiffPiece(change: .same, text: RichText("  |  "))) }
      pieces += cell
    }
    return pieces
  }

  private static func notes(on change: TreeDiff.Change) -> [String] {
    guard let before = change.before, let after = change.after else { return [] }
    var notes = [String]()
    if change.parts.contains(.type) { notes.append(String(localized: "Was: \(HistoryWords.name(of: before.type.known))", table: "History")) }
    if change.parts.contains(.check) {
      notes.append(after.isChecked ? String(localized: "Checked off", table: "History") : String(localized: "Not checked off anymore", table: "History"))
    }
    if change.parts.contains(.styles) { notes.append(String(localized: "Its style changed", table: "History")) }
    if change.parts.contains(.settings) { notes.append(String(localized: "Its settings changed", table: "History")) }
    if change.isMoved { notes.append(String(localized: "Moved", table: "History")) }
    return notes
  }
}

/// The list of changes in the parts it is shown in.
nonisolated struct ChangeList: Equatable, Sendable {
  enum Section: Identifiable, Equatable {
    case lines(id: String, [ChangeLine])
    /// A stretch nothing happened to, opened when asked for.
    case folded(id: String, [ChangeLine], blocks: Int)

    var id: String {
      switch self {
      case .lines(let id, _), .folded(let id, _, _): id
      }
    }
  }

  /// The page's own title, description and what else is not its blocks.
  let page: [ChangeLine]
  let values: [ChangeLine]
  let definitions: [ChangeLine]
  let sections: [Section]
  let added: Int
  let removed: Int
  let changed: Int

  var isEmpty: Bool { page.isEmpty && values.isEmpty && definitions.isEmpty && added + removed + changed == 0 }

  init(_ diff: SnapshotDiff, values: [CellChangeText]) {
    var page = [ChangeLine]()
    if !diff.title.isSame { page.append(ChangeLine(id: "title", mark: .changed, title: String(localized: "Title", table: "History"), pieces: diff.title.pieces)) }
    if !diff.summary.isSame {
      page.append(ChangeLine(id: "summary", mark: .changed, title: String(localized: "Description", table: "History"), pieces: diff.summary.pieces))
    }
    for field in SnapshotDiff.Field.allCases where diff.fields.contains(field) {
      page.append(ChangeLine(id: "field/\(field)", mark: .changed, title: HistoryWords.name(of: field)))
    }
    self.page = page
    self.values = values.map { value in
      let pieces = TextDiff(from: RichText(value.before), to: RichText(value.after)).pieces
      let name = value.name ?? String(localized: "Deleted property", table: "History")
      return ChangeLine(id: "value/\(value.id.text)", mark: .changed, title: name.isEmpty ? HistoryWords.name(of: .property(value.id)) : name, pieces: pieces)
    }
    definitions = diff.definitions.enumerated().map { index, change in
      let (subject, name) = (HistoryWords.name(of: change.subject), HistoryWords.title(change.name))
      return ChangeLine(id: "definition/\(index)", mark: ChangeLine.Mark(change.kind), title: String(localized: "\(subject) “\(name)”", table: "History"))
    }
    var columns = [String]()
    sections = diff.tree.isSame ? [] : diff.tree.sections().compactMap { Self.section($0, &columns) }
    added = diff.tree.count(.added)
    removed = diff.tree.count(.removed)
    changed = diff.tree.count(.changed) + diff.tree.count(.moved)
  }

  /// `columns` go on from one section to the next, since a table's rows follow it.
  private static func section(_ section: TreeDiff.Section, _ columns: inout [String]) -> Section? {
    func lines(_ blocks: [TreeDiff.Change]) -> [ChangeLine] {
      blocks.flatMap { change in
        if let table = change.after ?? change.before, table.type == .table { columns = table.attributes.tableColumns.map(\.id) }
        return ChangeLine.lines(of: change, columns: columns)
      }
    }
    switch section {
    case .shown(let blocks):
      let shown = lines(blocks)
      return shown.first.map { .lines(id: "shown/\($0.id)", shown) }
    case .folded(let blocks):
      let folded = lines(blocks)
      return folded.first.map { .folded(id: "folded/\($0.id)", folded, blocks: blocks.count) }
    }
  }
}
