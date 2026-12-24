import FolioCore

/// A key pressed while whole blocks are selected and no text has the caret.
nonisolated struct BlockKeyPress: Hashable {
  enum Key: Hashable {
    case up, down, left, right, pageUp, pageDown, home, end, enter, escape, tab, delete, space
  }

  let key: Key
  var isExtending = false
  var isToEnd = false
}

nonisolated enum BlockKeyAction: Equatable {
  case select(EditorSelection)
  case extend(from: BlockID, to: BlockID)
  case fold(BlockID, Bool)
  case open(BlockID)
  case delete, indent, outdent
}

/// The end of a selection that stays and the one that moves, as with Shift in a text.
nonisolated struct BlockCursor: Equatable {
  var anchor: BlockID
  var lead: BlockID

  init(anchor: BlockID, lead: BlockID) {
    self.anchor = anchor
    self.lead = lead
  }

  /// Nil without selected blocks. A selection made in another way starts anew at its ends.
  init?(_ known: BlockCursor?, in ids: [BlockID]) {
    guard let first = ids.first, let last = ids.last else { return nil }
    if let known, Set([known.anchor, known.lead]) == Set([first, last]) {
      self = known
    } else {
      self.init(anchor: first, lead: last)
    }
  }
}

nonisolated enum BlockKeys {
  /// What a key does; nil leaves it to the window. `page` is how many blocks Page Up and Page Down go.
  static func action(for press: BlockKeyPress, in editor: EditorState, cursor: BlockCursor?, page: Int) -> BlockKeyAction? {
    guard case .blocks(let ids) = editor.selection, let cursor = BlockCursor(cursor, in: ids) else { return nil }
    switch press.key {
    case .up: return move(press.isToEnd ? .max : 1, up: true, press, editor, cursor, ids)
    case .down: return move(press.isToEnd ? .max : 1, up: false, press, editor, cursor, ids)
    case .pageUp: return move(max(page, 1), up: true, press, editor, cursor, ids)
    case .pageDown: return move(max(page, 1), up: false, press, editor, cursor, ids)
    case .home: return move(.max, up: true, press, editor, cursor, ids)
    case .end: return move(.max, up: false, press, editor, cursor, ids)
    case .left: return ids.count == 1 ? closing(cursor.lead, editor) : nil
    case .right: return ids.count == 1 && isFolded(cursor.lead, editor) == true ? .fold(cursor.lead, false) : nil
    case .enter: return entering(ids, editor)
    case .space: return ids.count == 1 && editor.tree[cursor.lead]?.attributes.file != nil ? .open(cursor.lead) : nil
    case .escape: return .select(.none)
    case .tab: return press.isExtending ? .outdent : .indent
    case .delete: return .delete
    }
  }

  private static func move(_ steps: Int, up: Bool, _ press: BlockKeyPress, _ editor: EditorState, _ cursor: BlockCursor, _ ids: [BlockID]) -> BlockKeyAction? {
    let shown = editor.tree.shown(folded: editor.folded)
    let from = press.isExtending ? cursor.lead : (up ? ids.first : ids.last) ?? cursor.lead
    guard let index = shown.firstIndex(of: from), let last = shown.indices.last else { return nil }
    let goal = up ? index - min(steps, index) : index + min(steps, last - index)
    let target = shown[goal]
    if press.isExtending { return target == from ? nil : .extend(from: cursor.anchor, to: target) }
    // From a picture or a line across the page the caret goes on into the next text; a text that was selected as a block hands on to the next block.
    if steps == 1, ids.count == 1, target != from, editor.tree.text(at: .text(from)) == nil, let focus = up ? editor.focus(above: from) : editor.focus(below: from) {
      return .select(focus)
    }
    return ids == [target] ? nil : .select(.blocks([target]))
  }

  private static func isFolded(_ id: BlockID, _ editor: EditorState) -> Bool? {
    editor.tree[id]?.isFoldable == true ? editor.folded.contains(id) : nil
  }

  private static func closing(_ id: BlockID, _ editor: EditorState) -> BlockKeyAction? {
    if isFolded(id, editor) == false { return .fold(id, true) }
    let holder = editor.tree.ancestors(of: id).first { editor.tree[$0]?.type.known?.requiredParent == nil && editor.tree[$0]?.type != .known(.columns) }
    return holder.map { .select(.blocks([$0])) }
  }

  private static func entering(_ ids: [BlockID], _ editor: EditorState) -> BlockKeyAction? {
    if let id = ids.last, let text = editor.tree.text(at: .text(id)) { return .select(.caret(id, text.length)) }
    guard ids.count == 1, let id = ids.first else { return nil }
    if let grid = editor.tree.table(id), let row = grid.rows.first, let column = grid.columns.first {
      let cell = TextPlace.cell(row, column: column.id)
      return .select(.text(TextSelection(cell, caret: editor.tree.text(at: cell)?.length ?? 0)))
    }
    return .open(id)
  }
}
