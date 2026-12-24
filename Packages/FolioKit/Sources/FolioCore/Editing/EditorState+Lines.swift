import ShadowCore

extension EditorState {
  /// Return in a block's text. The text after the caret goes to a new block of the type that follows this one, first inside an open toggle, else after the block;
  /// what is nested stays with the first part. At the start of a line an empty block goes before it. An empty list item is outdented, and turned into a
  /// paragraph where it cannot be. Code gets a line break, and a block without text gets a paragraph after it.
  @discardableResult
  public mutating func splitBlock(_ id: BlockID, at range: Range<Int>) -> EditorSelection? {
    guard let block = tree[id] else { return nil }
    guard let type = block.type.known, type.hasText else { return addLine(after: id) }
    if type == .code { return insertLineBreak(in: .text(id), replacing: range) }
    if type == .paragraph, range.lowerBound >= block.text.length, let language = CodeFence.language(of: block.text) { return startCode(id, language) }
    if block.text.isEmpty, type.isListItem { return leaveList(id) }
    let range = block.text.fitted(range)
    let rest = block.text.replacing(range, with: .empty)
    var added = Block(id: newID(), type.continuation)
    if type.continuation == type { added.attributes.color = block.attributes.color }
    let opensInside = block.isFoldable && !folded.contains(id)
    return perform { tree in
      guard let position = tree.position(of: id) else { return nil }
      if range.lowerBound == 0, !rest.isEmpty {
        tree.update(id) { $0.text = rest }
        tree.insert([BlockBranch(added)], at: position)
        return .caret(id, 0)
      }
      let (head, tail) = rest.split(at: range.lowerBound)
      added.text = tail
      tree.update(id) { $0.text = head }
      tree.insert([BlockBranch(added)], at: opensInside ? BlockPosition(parent: id, index: 0) : BlockPosition(parent: position.parent, index: position.index + 1))
      return .caret(added.id, 0)
    }
  }

  @discardableResult
  public mutating func splitBlock(_ id: BlockID, at offset: Int) -> EditorSelection? { splitBlock(id, at: offset..<offset) }

  /// Shift-Return, and Return in code and in a table cell.
  @discardableResult
  public mutating func insertLineBreak(in place: TextPlace, replacing range: Range<Int>) -> EditorSelection? {
    guard let text = tree.text(at: place) else { return nil }
    let range = text.fitted(range)
    return perform { tree in
      tree.setText(text.replacing(range, with: RichText("\n", text.typingStyle(over: range))), at: place)
      return .text(TextSelection(place, caret: range.lowerBound + 1))
    }
  }

  /// Backspace at the start of a block's text. Another kind of line first becomes a paragraph, then a nested one is outdented, and then the text joins the text
  /// above. A block above without text is selected, for a second backspace to remove. Nil at the start of the page or of a column.
  @discardableResult
  public mutating func mergeBackward(_ id: BlockID) -> EditorSelection? {
    guard let block = tree[id], let type = block.type.known, type.hasText else { return nil }
    if type != .paragraph {
      return perform { tree in
        tree.turn(id, into: .paragraph)
        return .caret(id, 0)
      }
    }
    if tree.outdentParent(of: id) != nil {
      return perform { tree in tree.outdent([id]) ? .caret(id, 0) : nil }
    }
    guard let above = tree.lineAbove(id, folded: folded) else { return nil }
    guard let text = tree.text(at: .text(above)) else { return selectInstead(above, of: TextSelection(.text(id), caret: 0)) }
    if tree.isBlankLine(above), tree.parent(of: above) == tree.parent(of: id) {
      return perform { tree in
        tree.remove(above)
        return .caret(id, 0)
      }
    }
    let folded = folded
    return perform { tree in
      tree.join(id, into: above, folded: folded)
      return .caret(above, text.length)
    }
  }

  /// Forward delete at the end of a block's text: the text below joins it. A block below without text is selected first. Nil at the end of the page or a column.
  @discardableResult
  public mutating func mergeForward(_ id: BlockID) -> EditorSelection? {
    guard let text = tree.text(at: .text(id)), let below = tree.lineBelow(id, folded: folded) else { return nil }
    guard tree.text(at: .text(below)) != nil else { return selectInstead(below, of: TextSelection(.text(id), caret: text.length)) }
    if tree.isBlankLine(id), tree.parent(of: below) == tree.parent(of: id) {
      return perform { tree in
        tree.remove(id)
        return .caret(below, 0)
      }
    }
    let folded = folded
    return perform { tree in
      tree.join(below, into: id, folded: folded)
      return .caret(id, text.length)
    }
  }

  /// A new paragraph after a block, as Command-Return makes to leave code, a callout or a table. After a row of columns when the block is one of its columns.
  @discardableResult
  public mutating func addLine(after id: BlockID) -> EditorSelection? {
    tree.freestanding(id).flatMap(tree.position(after:)).flatMap { addLine(at: $0) }
  }

  /// Puts the caret in an empty paragraph at the end of the page, a new one unless the page ends with one: what a click below the text asks for.
  @discardableResult
  public mutating func focusEnd() -> EditorSelection? {
    if let last = tree.roots.last, tree.isBlankLine(last) { return land(.caret(last, 0)) }
    return addLine(at: tree.end(of: nil))
  }

  private mutating func addLine(at position: BlockPosition) -> EditorSelection? {
    let line = Block(id: newID())
    return perform { tree in
      guard tree.allows(line.type, under: position.parent) else { return nil }
      tree.insert([BlockBranch(line)], at: position)
      return .caret(line.id, 0)
    }
  }

  private mutating func leaveList(_ id: BlockID) -> EditorSelection? {
    perform { tree in
      if !tree.outdent([id]) { tree.turn(id, into: .paragraph) }
      return .caret(id, 0)
    }
  }

  private mutating func startCode(_ id: BlockID, _ language: String) -> EditorSelection? {
    perform { tree in
      tree.setText(.empty, at: .text(id))
      tree.turn(id, into: .code)
      tree.update(id) { $0.attributes.language = language.isEmpty ? nil : language }
      return .caret(id, 0)
    }
  }

  private mutating func selectInstead(_ id: BlockID, of caret: TextSelection) -> EditorSelection {
    let selected = land(.blocks([id]))
    comeback = Comeback(selected: id, caret: caret)
    return selected
  }
}

extension BlockTree {
  /// The shown line read just before a block in the same column; a table or a row of columns counts as one.
  func lineAbove(_ id: BlockID, folded: Set<BlockID>) -> BlockID? {
    guard let position = position(of: id) else { return nil }
    guard position.index > 0 else { return position.parent.flatMap { type(of: $0)?.hasText ?? true ? $0 : nil } }
    var line = children(of: position.parent)[position.index - 1]
    while !holdsApart(line), !hidesChildren(line, folded), let last = children(of: line).last { line = last }
    return line
  }

  func lineBelow(_ id: BlockID, folded: Set<BlockID>) -> BlockID? {
    if !holdsApart(id), !hidesChildren(id, folded), let first = children(of: id).first { return first }
    var line = id
    while let position = position(of: line) {
      let siblings = children(of: position.parent)
      if position.index + 1 < siblings.count { return siblings[position.index + 1] }
      guard let parent = position.parent, type(of: parent)?.hasText ?? true else { return nil }
      line = parent
    }
    return nil
  }

  private func holdsApart(_ id: BlockID) -> Bool { type(of: id).map { $0 == .columns || $0 == .column || $0 == .table || $0 == .conditional } ?? false }
}
