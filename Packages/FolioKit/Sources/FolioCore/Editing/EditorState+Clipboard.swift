import ShadowCore

extension EditorState {
  /// Blocks as they are put on the clipboard: outermost ones with what is nested in them, table rows in a table of their own and columns as their blocks.
  public func copy(_ ids: [BlockID]) -> [BlockBranch] {
    var copied = [BlockBranch]()
    for id in tree.outermost(ids) {
      guard let branch = tree.branch(of: id) else { continue }
      switch branch.block.type.known {
      case .column: copied += branch.children
      case .tableRow:
        guard let table = tree.ownTable(of: id).flatMap({ tree[$0] }) else {
          copied.append(branch)
          continue
        }
        if copied.last?.block.id == table.id { copied[copied.count - 1].children.append(branch) } else { copied.append(BlockBranch(table, [branch])) }
      default: copied.append(branch)
      }
    }
    return copied
  }

  /// The selected blocks or, for a range, the selected part of the text as one line, which keeps its type when all of it is selected.
  public func copySelection() -> [BlockBranch] {
    switch selection {
    case .none: return []
    case .blocks(let ids): return copy(ids)
    case .text(let current):
      guard !current.isCaret, let text = tree.text(at: current.place) else { return [] }
      let part = text.slice(current.range)
      guard current.place == .text(current.place.block), let block = tree[current.place.block], part == text || block.type == .code else {
        return [BlockBranch(Block(.paragraph, part))]
      }
      var line = block
      line.text = part
      return [BlockBranch(line)]
    }
  }

  @discardableResult
  public mutating func cutSelection() -> (copied: [BlockBranch], selection: EditorSelection)? {
    let copied = copySelection()
    guard !copied.isEmpty, let selection = deleteSelection() else { return nil }
    return (copied, selection)
  }

  /// Takes out the selected text or blocks. Nil at a caret.
  @discardableResult
  public mutating func deleteSelection() -> EditorSelection? {
    switch selection {
    case .none: nil
    case .blocks(let ids): delete(ids)
    case .text(let current): current.isCaret ? nil : replaceText(at: current, with: .empty)
    }
  }

  /// Puts blocks in at the caret, over a selected range, under new ids. One line of text joins the text around the caret; anything else goes after the block, or
  /// in place of an empty one. Code, a caption and a cell take the words, and a cell takes a table cell by cell. After selected blocks, and at the end of the page
  /// when nothing is selected.
  @discardableResult
  public mutating func paste(_ branches: [BlockBranch]) -> EditorSelection? {
    guard !branches.isEmpty else { return nil }
    guard case .text(let current) = selection, let text = tree.text(at: current.place), let block = tree[current.place.block] else {
      let anchor = selection.blockIDs.last.flatMap(tree.freestanding)
      return insert(renewed(branches), at: anchor.flatMap(tree.position(after:)) ?? tree.end(of: nil))
    }
    guard current.place == .text(block.id), block.type != .code else {
      if case .cell = current.place, branches.count == 1, let grid = branches.first.flatMap(Self.grid(of:)) { return paste(grid: grid) }
      let lines = branches.flatMap(Self.lines(of:))
      return replaceText(at: current, with: lines.dropFirst().reduce(lines.first ?? .empty) { $0 + "\n" + $1 })
    }
    let rest = text.replacing(text.fitted(current.range), with: .empty)
    let isEmptyLine = rest.isEmpty && tree.children(of: block.id).isEmpty
    if branches.count == 1, let line = branches.first, line.children.isEmpty, let type = line.block.type.known, type.hasText, type != .code,
      type == .paragraph || !isEmptyLine || block.type != .paragraph
    {
      return replaceText(at: current, with: line.block.text)
    }
    let parent = tree.parent(of: block.id)
    let added = fitted(renewed(branches), under: parent)
    return perform { tree in
      guard !added.isEmpty, let position = tree.position(of: block.id) else { return nil }
      if isEmptyLine {
        tree.remove(block.id)
        return tree.focus(onLastOf: tree.insert(added, at: position))
      }
      if rest != text { tree.setText(rest, at: .text(block.id)) }
      return tree.focus(onLastOf: tree.insert(added, at: BlockPosition(parent: parent, index: position.index + 1)))
    }
  }

  private static func grid(of branch: BlockBranch) -> [[RichText]]? {
    guard branch.block.type == .table || branch.block.type == .tableRow else { return nil }
    let tree = BlockTree(PageID(branch.block.id.uuid), [branch])
    return tree.table(branch.block.id).map { grid in
      grid.rows.map { row in
        let cells = tree[row]?.attributes.cells ?? [:]
        return grid.columns.map { cells[$0.id] ?? .empty }
      }
    }
  }

  /// The words of blocks as lines of text, for places that hold no blocks.
  private static func lines(of branch: BlockBranch) -> [RichText] {
    let block = branch.block
    let own: [RichText]
    switch block.type.known {
    case .table, .tableRow: return (grid(of: branch) ?? []).map { row in row.dropFirst().reduce(row.first ?? .empty) { $0 + "\t" + $1 } }
    case .some(let type) where type.hasText: own = [block.text]
    case .image, .file, .bookmark: own = [block.attributes.caption, RichText(block.attributes.url ?? block.attributes.file?.name ?? "")].filter { !$0.isEmpty }
    default: own = block.text.isEmpty ? [] : [block.text]
    }
    return own + branch.children.flatMap(lines(of:))
  }
}
