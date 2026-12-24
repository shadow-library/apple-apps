import Foundation
import ShadowCore

extension EditorState {
  /// Tab: nests blocks in the one before them. Blocks inside another chosen one go along with it, and neighbours stay neighbours.
  @discardableResult
  public mutating func indent(_ ids: [BlockID]) -> EditorSelection? {
    let selection = selection
    return perform { tree in
      var changed = false
      for run in tree.runs(of: tree.outermost(ids)) where tree.indent(run) != nil { changed = true }
      return changed ? selection : nil
    }
  }

  /// Shift-Tab: moves blocks out of the one they are in. What follows them there goes along, so that the page reads in the same order as before.
  @discardableResult
  public mutating func outdent(_ ids: [BlockID]) -> EditorSelection? {
    let selection = selection
    return perform { tree in
      var changed = false
      for run in tree.runs(of: tree.outermost(ids)) where tree.outdent(run) { changed = true }
      return changed ? selection : nil
    }
  }

  /// Moves blocks, in reading order, to a place; the index counts what is there before the move. Refused inside themselves and where they cannot be.
  @discardableResult
  public mutating func move(_ ids: [BlockID], to position: BlockPosition) -> EditorSelection? {
    let selection = selection
    return perform { tree in tree.relocate(ids, to: position) ? selection : nil }
  }

  /// Moves blocks over the one before them, or out of the block, or above the row of columns, they are first in.
  @discardableResult
  public mutating func moveUp(_ ids: [BlockID]) -> EditorSelection? {
    guard let first = tree.outermost(ids).first, let position = tree.position(of: first) else { return nil }
    if position.index > 0 { return move(ids, to: BlockPosition(parent: position.parent, index: position.index - 1)) }
    return tree.edge(of: position.parent).flatMap(tree.position(before:)).flatMap { move(ids, to: $0) }
  }

  @discardableResult
  public mutating func moveDown(_ ids: [BlockID]) -> EditorSelection? {
    guard let last = tree.outermost(ids).last, let position = tree.position(of: last) else { return nil }
    if position.index + 1 < tree.children(of: position.parent).count { return move(ids, to: BlockPosition(parent: position.parent, index: position.index + 2)) }
    return tree.edge(of: position.parent).flatMap(tree.position(after:)).flatMap { move(ids, to: $0) }
  }

  /// Turns lines into another kind of line, their ids, colors and nested blocks staying. Blocks without text, such as a page link or a database view, are left
  /// as they are. `toggleable` makes a heading fold what is nested in it.
  @discardableResult
  public mutating func turnInto(_ type: BlockType, toggleable: Bool = false, _ ids: [BlockID]) -> EditorSelection? {
    guard type.hasText else { return nil }
    let selection = selection
    return perform { tree in
      for id in ids where tree.type(of: id)?.hasText ?? false { tree.turn(id, into: type, toggleable: toggleable) }
      return selection
    }
  }

  /// Puts blocks in at a place under new ids where theirs are taken, and selects the end of them. Structure that cannot stand there is mended: a loose column
  /// becomes its blocks and loose table rows a table.
  @discardableResult
  public mutating func insert(_ branches: [BlockBranch], at position: BlockPosition) -> EditorSelection? {
    let branches = fitted(branches, under: position.parent)
    return perform { tree in
      guard !branches.isEmpty, branches.allSatisfy({ tree.allows($0.block.type, under: position.parent) }) else { return nil }
      return tree.focus(onLastOf: tree.insert(branches, at: position))
    }
  }

  @discardableResult
  public mutating func insert(_ branches: [BlockBranch], after id: BlockID) -> EditorSelection? { tree.position(after: id).flatMap { insert(branches, at: $0) } }

  @discardableResult
  public mutating func insert(_ branches: [BlockBranch], before id: BlockID) -> EditorSelection? { tree.position(before: id).flatMap { insert(branches, at: $0) } }

  /// Takes over a page that something working on all of it changed, such as a replacement of words, as one undo step.
  @discardableResult
  public mutating func apply(_ edited: BlockTree) -> EditorSelection? {
    guard edited.page == page, edited != tree else { return nil }
    let selection = selection
    return perform { tree in
      tree = edited
      return selection
    }
  }

  /// Adds one block where the caret is, as a menu does: an empty line turns into it, any other block gets it right after. Lines, the first cell of a table
  /// and the first column take the caret; from any other block it goes to the line after it, a new one at the end.
  @discardableResult
  public mutating func insertBlock(_ branch: BlockBranch, at id: BlockID? = nil) -> EditorSelection? {
    let makeID = makeID
    let anchor = (id ?? selection.blockIDs.last).flatMap(tree.freestanding)
    let branches = fitted([branch], under: nil)
    guard branches.count == 1, let branch = branches.first else { return insert(branches, at: anchor.flatMap(tree.position(after:)) ?? tree.end(of: nil)) }
    return perform { tree in
      guard let anchor, let line = tree[anchor], let position = tree.position(after: anchor) else {
        tree.insert([branch], at: tree.end(of: nil))
        return tree.focus(after: branch, makeID)
      }
      guard line.type.known?.hasText ?? false, line.text.isEmpty else {
        tree.insert([branch], at: position)
        return tree.focus(after: branch, makeID)
      }
      let turned = branch.block.copy(id: anchor)
      tree.update(anchor) { $0 = turned }
      tree.releaseChildren(of: anchor)
      tree.insert(branch.children, at: BlockPosition(parent: anchor, index: 0))
      return tree.focus(after: BlockBranch(turned, branch.children), makeID)
    }
  }

  /// Takes blocks out with everything nested in them. A column left empty goes, and a row of columns with one left dissolves.
  @discardableResult
  public mutating func delete(_ ids: [BlockID]) -> EditorSelection? {
    let chosen = tree.outermost(ids)
    guard !chosen.isEmpty else { return nil }
    let target: EditorSelection = if let comeback, chosen == [comeback.selected] { .text(comeback.caret) } else { focus(without: chosen) }
    return perform { tree in
      let parents = Set(chosen.map(tree.parent(of:)))
      tree.removeAll(chosen)
      for parent in tree.known(parents) { tree.tidy(parent) }
      return target
    }
  }

  /// Copies blocks with everything nested in them, right after themselves, and selects the copies. Links between the copied blocks point into the copies.
  @discardableResult
  public mutating func duplicate(_ ids: [BlockID]) -> EditorSelection? {
    let runs = tree.runs(of: tree.outermost(ids))
    let copies = BranchCopy.renewed(runs.map { $0.compactMap(tree.branch(of:)) }, on: page, newID)
    return perform { tree in
      var added = [BlockID]()
      for (run, copy) in zip(runs, copies) {
        guard let last = run.last, let position = tree.position(after: last) else { continue }
        added += tree.insert(copy, at: position)
      }
      return added.isEmpty ? nil : .blocks(added)
    }
  }

  /// The color of lines, or the background of callouts; nil takes it away.
  @discardableResult
  public mutating func setColor(_ color: FolioColor?, of ids: [BlockID]) -> EditorSelection? {
    updateAttributes(of: ids) { $0.color = color }
  }

  @discardableResult
  public mutating func updateAttributes(of ids: [BlockID], _ change: (inout BlockAttributes) -> Void) -> EditorSelection? {
    let selection = selection
    return perform { tree in
      for id in ids { tree.update(id) { change(&$0.attributes) } }
      return selection
    }
  }

  /// Checks to-dos, or unchecks them when all of them are checked.
  @discardableResult
  public mutating func toggleCheck(_ ids: [BlockID]) -> EditorSelection? {
    let todos = ids.filter { tree.type(of: $0) == .todo }
    let checks = !todos.allSatisfy { tree[$0]?.isChecked ?? false }
    let selection = selection
    return perform { tree in
      for id in todos { tree.update(id) { $0.isChecked = checks } }
      return selection
    }
  }

  /// Where the focus goes when blocks are taken out: the text just above them or just below, else the nearest text.
  func focus(without ids: [BlockID]) -> EditorSelection {
    let gone = Set(ids.flatMap(tree.subtree(of:)))
    let shown = tree.shown(folded: folded)
    guard let first = shown.firstIndex(where: gone.contains) else { return selection }
    let above = shown[..<first].reversed()
    let below = shown[first...].filter { !gone.contains($0) }
    let isText = { (id: BlockID) in tree.type(of: id)?.hasText ?? false }
    if let next = above.first, isText(next) { return tree.focus(on: next, atEnd: true) }
    if let next = below.first, isText(next) { return tree.focus(on: next, atEnd: false) }
    if let next = above.first(where: isText) { return tree.focus(on: next, atEnd: true) }
    return below.first(where: isText).map { tree.focus(on: $0, atEnd: false) } ?? .none
  }

  func fitted(_ branches: [BlockBranch], under parent: BlockID?) -> [BlockBranch] {
    BranchCopy.freed(BranchRepair(newID: newID).mended(branches, under: parent.flatMap(tree.type(of:))), in: tree, newID)
  }
}

extension BlockTree {
  /// Moves blocks with the rules of what goes where, and tidies up where they were. False when nothing changed place.
  mutating func relocate(_ ids: [BlockID], to position: BlockPosition) -> Bool {
    let chosen = outermost(ids)
    guard !chosen.isEmpty, chosen.allSatisfy({ id in self[id].map { allows($0.type, under: position.parent) } ?? false }) else { return false }
    if let parent = position.parent, chosen.contains(where: { $0 == parent || isInside(parent, $0) }) { return false }
    let parents = Set(chosen.map(parent(of:)))
    let before = children(of: position.parent)
    var moved = self
    moved.move(chosen, to: position)
    guard moved.children(of: position.parent) != before else { return false }
    for parent in moved.known(parents) where parent != position.parent { moved.tidy(parent) }
    self = moved
    return true
  }

  /// What a block leaves when it goes past the end of its siblings: the block it is nested in, or the row its column is in.
  func edge(of parent: BlockID?) -> BlockID? {
    guard let parent else { return nil }
    switch type(of: parent) {
    case .column: return self.parent(of: parent) ?? parent
    case .columns, .table: return nil
    default: return parent
    }
  }

  func known(_ parents: Set<BlockID?>) -> [BlockID] { parents.compactMap(\.self).sorted() }

  func focus(onLastOf ids: [BlockID]) -> EditorSelection {
    let last = ids.last.flatMap { subtree(of: $0).last }
    return last.flatMap { type(of: $0)?.hasText ?? false ? focus(on: $0, atEnd: true) : nil } ?? .blocks(ids)
  }

  /// The block itself, or the table or row of columns that a row or column is part of.
  func freestanding(_ id: BlockID) -> BlockID? {
    var id = id
    while type(of: id)?.requiredParent != nil, let parent = parent(of: id) { id = parent }
    return contains(id) ? id : nil
  }

  mutating func focus(after branch: BlockBranch, _ makeID: () -> UUID) -> EditorSelection {
    let id = branch.block.id
    switch branch.block.type.known {
    case .some(let type) where type.hasText: return focus(on: id, atEnd: true)
    case .table:
      if let grid = table(id), let row = grid.rows.first, let column = grid.columns.first { return .text(TextSelection(.cell(row, column: column.id), caret: 0)) }
    case .columns:
      if let first = children(of: id).first.flatMap({ children(of: $0).first }) { return focus(on: first, atEnd: false) }
    default: break
    }
    guard let position = position(after: id) else { return .blocks([id]) }
    let siblings = children(of: position.parent)
    if position.index < siblings.count { return type(of: siblings[position.index])?.hasText ?? false ? focus(on: siblings[position.index], atEnd: false) : .blocks([id]) }
    let line = Block(id: BlockID(makeID()))
    guard allows(line.type, under: position.parent) else { return .blocks([id]) }
    insert([BlockBranch(line)], at: position)
    return .caret(line.id, 0)
  }
}
