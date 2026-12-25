/// A block as a line of the page: how deep it is nested, and its number in a list.
public struct BlockRow: Hashable, Sendable, Identifiable {
  public let id: BlockID
  public let depth: Int
  /// `1`, `a` or `i`, by how deep the numbered list is nested in others; nil for any other block.
  public let number: String?
  public let isFoldable: Bool
  public let isFolded: Bool
}

extension BlockTree {
  /// The lines under a parent as they are drawn, without what a folded block hides. A table and a row of columns are one line each: a table's cells are in
  /// `table`, and the blocks of a column are asked for under its own id. What two devices' edits left where it cannot be is drawn too, so that nothing is hidden: a
  /// column without its row as its blocks, a table row without its table as a table, and a block right in a table or in a row of columns nested below it.
  public func rows(in parent: BlockID? = nil, folded: Set<BlockID> = []) -> [BlockRow] {
    struct Level {
      let parent: BlockID?
      let depth: Int
      let listDepth: Int
      var rest: ArraySlice<BlockID>
      var ordinal = 0
    }
    var rows = [BlockRow]()
    var open = [Level(parent: parent, depth: 0, listDepth: 0, rest: children(of: parent)[...])]
    while var level = open.popLast() {
      guard let id = level.rest.popFirst() else { continue }
      guard let block = self[id] else {
        open.append(level)
        continue
      }
      level.ordinal = block.type == .numbered ? level.ordinal + 1 : 0
      open.append(level)
      if block.type == .column, level.parent.flatMap(type(of:)) != .columns {
        open.append(Level(parent: id, depth: level.depth, listDepth: level.listDepth, rest: children(of: id)[...]))
        continue
      }
      let hides = hidesChildren(id, folded)
      let number = level.ordinal > 0 ? ListNumber.text(level.ordinal, depth: level.listDepth) : nil
      rows.append(BlockRow(id: id, depth: level.depth, number: number, isFoldable: block.isFoldable, isFolded: hides))
      guard !hides else { continue }
      let inner = loose(in: id) ?? children(of: id)
      open.append(Level(parent: id, depth: level.depth + 1, listDepth: level.listDepth + (level.ordinal > 0 ? 1 : 0), rest: inner[...]))
    }
    return rows
  }

  /// The blocks that take the focus, in reading order: every shown one but table rows, columns and their row, which only hold others.
  public func shown(folded: Set<BlockID> = []) -> [BlockID] {
    var shown = [BlockID]()
    var stack = Array(roots.reversed())
    while let id = stack.popLast() {
      let type = type(of: id)
      if !(type == .columns || type == .column || (type == .tableRow && ownTable(of: id) != nil)) { shown.append(id) }
      if !hidesChildren(id, folded) { stack.append(contentsOf: (columns(of: id) + (loose(in: id) ?? children(of: id))).reversed()) }
    }
    return shown
  }

  /// The columns of a row of them, in order.
  public func columns(of row: BlockID) -> [BlockID] { type(of: row) == .columns ? children(of: row).filter { type(of: $0) == .column } : [] }

  /// What is in a table or a row of columns without being a part of it; nil for other blocks.
  private func loose(in id: BlockID) -> [BlockID]? {
    guard let type = type(of: id), type == .table || type == .columns else { return nil }
    return children(of: id).flatMap { child in
      guard self.type(of: child)?.requiredParent == type else { return [child] }
      return type == .table ? children(of: child) : []
    }
  }
}

enum ListNumber {
  static func text(_ ordinal: Int, depth: Int) -> String {
    switch depth % 3 {
    case 1: letters(ordinal)
    case 2: (1..<4000).contains(ordinal) ? roman(ordinal) : String(ordinal)
    default: String(ordinal)
    }
  }

  private static func letters(_ ordinal: Int) -> String {
    var text = ""
    var rest = ordinal
    while rest > 0 {
      let (quotient, digit) = (rest - 1).quotientAndRemainder(dividingBy: 26)
      text = String(UnicodeScalar(UInt8(ascii: "a") + UInt8(digit))) + text
      rest = quotient
    }
    return text
  }

  private static let numerals = [
    (1000, "m"), (900, "cm"), (500, "d"), (400, "cd"), (100, "c"), (90, "xc"), (50, "l"), (40, "xl"), (10, "x"), (9, "ix"), (5, "v"), (4, "iv"), (1, "i"),
  ]

  private static func roman(_ ordinal: Int) -> String {
    var rest = ordinal
    return numerals.reduce(into: "") { text, numeral in
      text += String(repeating: numeral.1, count: rest / numeral.0)
      rest %= numeral.0
    }
  }
}

extension EditorState {
  public var rows: [BlockRow] { tree.rows(folded: folded) }

  /// The shown block read before or after one; nil at the ends of the page.
  public func block(above id: BlockID) -> BlockID? { neighbor(of: id, -1) }
  public func block(below id: BlockID) -> BlockID? { neighbor(of: id, 1) }

  public var firstBlock: BlockID? { tree.shown(folded: folded).first }
  public var lastBlock: BlockID? { tree.shown(folded: folded).last }

  /// The end of what is above a block: a caret when it is text, otherwise the block itself. Nil at the start of the page.
  public func focus(above id: BlockID) -> EditorSelection? { block(above: id).map { tree.focus(on: $0, atEnd: true) } }
  public func focus(below id: BlockID) -> EditorSelection? { block(below: id).map { tree.focus(on: $0, atEnd: false) } }

  private func neighbor(of id: BlockID, _ step: Int) -> BlockID? {
    let shown = tree.shown(folded: folded)
    guard let index = shown.firstIndex(of: id), shown.indices.contains(index + step) else { return nil }
    return shown[index + step]
  }
}

extension BlockTree {
  func focus(on id: BlockID, atEnd: Bool) -> EditorSelection {
    guard let text = text(at: .text(id)) else { return .blocks([id]) }
    return .caret(id, atEnd ? text.length : 0)
  }
}
