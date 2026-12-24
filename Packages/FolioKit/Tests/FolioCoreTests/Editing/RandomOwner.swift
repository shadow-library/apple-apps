import Foundation
import ShadowTestSupport

@testable import FolioCore

/// An owner who does anything the screen lets them do. Each character typed is one of its own, so that it can be told where it went.
struct RandomOwner {
  private(set) var next: UInt32
  /// What the last command was allowed to take away.
  private(set) var forgotten = Set<Character>()
  private(set) var last = ""

  init(first: UInt32 = 0) { next = 0xF0000 + first }

  mutating func word(_ generator: inout SeededGenerator, _ length: ClosedRange<Int> = 0...3) -> String {
    String(
      (0..<Int.random(in: length, using: &generator)).compactMap { _ -> Character? in
        next += 1
        return UnicodeScalar(next).map(Character.init)
      })
  }

  mutating func branches(_ generator: inout SeededGenerator, count: ClosedRange<Int>, depth: Int = 0) -> [BlockBranch] {
    (0..<Int.random(in: count, using: &generator)).map { _ in
      let type = BlockType.allCases.randomElement(using: &generator) ?? .paragraph
      var block = Block(id: BlockID(UUID(uuid: generator.uuid())), type, type.hasText ? RichText(word(&generator)) : .empty)
      if type.isHeading { block.attributes.isToggleable = Bool.random(using: &generator) }
      if type.hasCaption { block.attributes.caption = RichText(word(&generator)) }
      if type == .table { block.attributes.tableColumns = ["a", "b"].map { TableColumn(id: $0) } }
      if type == .tableRow { block.attributes.cells = ["a": RichText(word(&generator)), "b": RichText(word(&generator))] }
      return BlockBranch(block, depth < 3 ? branches(&generator, count: 0...2, depth: depth + 1) : [])
    }
  }

  mutating func page(_ generator: inout SeededGenerator, id: PageID = .new(), blocks: ClosedRange<Int> = 0...6) -> BlockTree {
    BlockTree(id, BranchRepair(newID: { .new() }).mended(branches(&generator, count: blocks), under: nil))
  }

  /// Does one thing to the page and says whether it could take words away.
  mutating func act(on editor: inout EditorState, _ generator: inout SeededGenerator, at now: Date = .distantPast) {
    forgotten = []
    let all = editor.tree.ordered
    guard let id = all.randomElement(using: &generator) else {
      last = "focusEnd"
      editor.focusEnd()
      return
    }
    let ids = Array(all.shuffled(using: &generator).prefix(Int.random(in: 1...3, using: &generator)))
    let place = Self.places(of: id, in: editor.tree).randomElement(using: &generator)
    let length = place.flatMap { editor.tree.text(at: $0) }?.length ?? 0
    let offset = Int.random(in: 0...length, using: &generator)
    let kind = Int.random(in: 0..<42, using: &generator)
    last = "\(kind) on \(id)"
    switch kind {
    case 0...5:
      guard let place else { return }
      editor.select(.text(TextSelection(place, caret: offset)))
      editor.insertText(word(&generator, 1...3), in: place, at: now)
    case 6:
      guard let place else { return }
      let range = min(offset, length)..<max(offset, min(length, offset + 2))
      let fitted = editor.tree.text(at: place)?.fitted(range) ?? range
      forgotten = Self.characters(editor.tree.text(at: place)?.slice(fitted).plain ?? "")
      editor.insertText(word(&generator), replacing: range, in: place, at: now)
    case 7...9: editor.splitBlock(id, at: offset)
    case 10...12: editor.mergeBackward(id)
    case 13: editor.mergeForward(id)
    case 14, 15:
      let order = editor.tree.ordered
      if editor.indent(ids) != nil, editor.tree.ordered != order { last = "indent changed the order" }
    case 16, 17:
      let order = editor.tree.ordered
      if editor.outdent(ids) != nil, editor.tree.ordered != order { last = "outdent changed the order" }
    case 18: editor.moveUp(ids)
    case 19: editor.moveDown(ids)
    case 20:
      let parent = Bool.random(using: &generator) ? id : editor.tree.parent(of: id)
      editor.move(ids, to: BlockPosition(parent: parent, index: Int.random(in: 0...3, using: &generator)))
    case 21, 22: editor.turnInto(BlockType.allCases.randomElement(using: &generator) ?? .code, toggleable: Bool.random(using: &generator), ids)
    case 23, 24:
      let edges: [DropTarget.Edge] = [.before, .after, .inside, .leading, .trailing]
      editor.drop(ids, on: DropTarget(id, edges.randomElement(using: &generator) ?? .after))
    case 25: editor.insert(branches(&generator, count: 1...2), after: id)
    case 26:
      forgotten = Self.words(ids.flatMap(editor.tree.subtree(of:)), in: editor.tree)
      editor.delete(ids)
    case 27: editor.duplicate(ids)
    case 28: editor.toggleCheck(ids)
    case 29: editor.setFolded(Bool.random(using: &generator), id)
    case 30:
      editor.select(.blocks(ids))
      editor.toggle(.bold)
    case 31:
      if let place { editor.select(.text(TextSelection(place, caret: offset))) } else { editor.select(.blocks([id])) }
      editor.paste(branches(&generator, count: 1...3))
    case 32: editor.insertTable(rows: 2, columns: 2, at: id)
    case 33: editor.insertColumns(3, at: id)
    case 34:
      editor.addColumn(toRow: id)
      editor.addRow(to: id)
      editor.addColumn(to: id, at: 1)
    case 35: editor.removeColumn(id)
    case 36:
      guard let grid = editor.tree.table(id), let column = grid.columns.randomElement(using: &generator) else { return }
      forgotten = Set(grid.rows.flatMap { Self.characters(editor.tree[$0]?.attributes.cells[column.id]?.plain ?? "") })
      editor.removeColumn(column.id, of: id)
    case 37:
      guard editor.tree.type(of: id) == .tableRow else { return }
      forgotten = Self.words(editor.tree.subtree(of: id), in: editor.tree)
      editor.removeRow(id)
    case 38:
      guard let place, editor.tree.type(of: id) != .code else { return }
      editor.select(.text(TextSelection(place, caret: 0)))
      editor.insertText(["# ", "- ", "[] ", "``` ", "---", "**x**"].randomElement(using: &generator) ?? "", in: place, at: now)
      editor.applyShortcut()
    case 39:
      guard case .text(let own)? = place, let command = SlashCommand.all.randomElement(using: &generator) else { return }
      editor.select(.caret(own, 0))
      editor.insertText("/", in: .text(own), at: now)
      editor.apply(command)
    case 40: editor.undo()
    case 41: editor.redo()
    default: return
    }
  }

  static func places(of id: BlockID, in tree: BlockTree) -> [TextPlace] {
    var places = [TextPlace.text(id), .caption(id)]
    if let table = tree.parent(of: id) { places += (tree.table(table)?.columns ?? []).map { .cell(id, column: $0.id) } }
    return places.filter { tree.text(at: $0) != nil }
  }

  static func characters(_ text: String) -> Set<Character> { Set(text.filter { ($0.unicodeScalars.first?.value ?? 0) >= 0xF0000 }) }

  static func characters(_ ids: some Sequence<BlockID>, in tree: BlockTree) -> Set<Character> {
    ids.reduce(into: []) { result, id in for place in places(of: id, in: tree) { result.formUnion(characters(tree.text(at: place)?.plain ?? "")) } }
  }

  /// Every word there is, whether or not it is in a place this build shows.
  static func words(_ ids: some Sequence<BlockID>, in tree: BlockTree) -> Set<Character> {
    ids.reduce(into: []) { result, id in
      guard let block = tree[id] else { return }
      result.formUnion(characters(block.text.plain + block.attributes.caption.plain))
      for cell in block.attributes.cells.values { result.formUnion(characters(cell.plain)) }
    }
  }

  static func characters(of tree: BlockTree) -> Set<Character> { characters(tree.ordered, in: tree) }
}

extension SeededGenerator {
  mutating func uuid() -> uuid_t {
    let (high, low) = (next(), next())
    return withUnsafeBytes(of: (high, low)) { $0.load(as: uuid_t.self) }
  }
}

/// What is wrong with an editor, or nil.
func fault(in editor: EditorState) -> String? {
  let tree = editor.tree
  guard tree.ordered.count == tree.count else { return "a block is out of reach" }
  for id in tree.ordered {
    guard let type = tree.type(of: id) else { continue }
    let parent = tree.parent(of: id).flatMap(tree.type(of:))
    if let required = type.requiredParent {
      if parent != required { return "\(type) is under \(String(describing: parent))" }
    } else if let parent, !parent.acceptsChildren {
      return "\(type) is under \(parent)"
    }
    if type == .columns, tree.children(of: id).count < 2 { return "a row of columns has \(tree.children(of: id).count)" }
    if type == .column || type == .table, tree.children(of: id).isEmpty { return "a \(type) is empty" }
  }
  guard editor.dirtyBlocks == Set(BlockPatch(from: editor.base, to: tree).entries.keys) else { return "the dirty blocks are not those that changed" }
  if case .text(let current) = editor.selection {
    guard let text = tree.text(at: current.place), text.fitted(current.range) == current.range else { return "the selection is not in its text" }
  }
  let shown = Set(tree.shown(folded: editor.folded))
  for id in editor.selection.blockIDs {
    guard tree.contains(id) else { return "a selected block is gone" }
    if case .blocks = editor.selection { continue }
    if !shown.contains(id), tree.type(of: id) != .tableRow { return "the selection is hidden" }
  }
  return nil
}
