import ShadowCore

/// How a row's width is shared among its columns, in thousandths that always add up to all of it, whatever two devices left stored.
public enum ColumnShares {
  public static let whole = 1000
  public static let minimum = 50

  /// The shares of a row of columns, in order. Columns without a stored share have equal parts of what the others leave.
  public static func shares(of row: BlockID, in tree: BlockTree) -> [Int] {
    let stored = tree.columns(of: row).map { tree[$0]?.attributes.columnPermille }
    let open = stored.count { $0 == nil }
    let left = max(whole - stored.compactMap(\.self).reduce(0, +), 0)
    return fitted(stored.map { $0 ?? max(left / max(open, 1), minimum) })
  }

  /// The shares after a divider moved by so many thousandths, for drawing it while it is dragged.
  public static func moved(_ shares: [Int], divider index: Int, by delta: Int) -> [Int] {
    guard shares.indices.contains(index), shares.indices.contains(index + 1) else { return shares }
    let both = shares[index] + shares[index + 1]
    let least = min(minimum, both / 2)
    var moved = shares
    moved[index] = min(max(shares[index] + min(max(delta, -whole), whole), least), both - least)
    moved[index + 1] = both - moved[index]
    return moved
  }

  static func fitted(_ weights: [Int]) -> [Int] {
    guard !weights.isEmpty else { return [] }
    let least = min(minimum, whole / weights.count)
    let total = max(weights.reduce(0, +), 1)
    var shares = weights.map { max($0 * whole / total, least) }
    var rest = whole - shares.reduce(0, +)
    while rest != 0 {
      let step = rest > 0 ? 1 : -1
      for index in shares.indices.sorted(by: { (shares[$1], $0) < (shares[$0], $1) }) where rest != 0 && shares[index] + step >= least {
        shares[index] += step
        rest -= step
      }
    }
    return shares
  }
}

extension EditorState {
  public static let maximumColumns = 8

  /// Makes a row of empty columns where the caret is.
  @discardableResult
  public mutating func insertColumns(_ count: Int = 2, at id: BlockID? = nil) -> EditorSelection? {
    let columns = (0..<min(max(count, 2), Self.maximumColumns)).map { _ in emptyColumn() }
    return insertBlock(BlockBranch(Block(id: newID(), .columns), columns), at: id)
  }

  /// Adds an empty column to a row of them, at an index or at the end. The others give it an equal part of their width.
  @discardableResult
  public mutating func addColumn(toRow row: BlockID, at index: Int? = nil) -> EditorSelection? {
    guard tree.type(of: row) == .columns, tree.columns(of: row).count < Self.maximumColumns else { return nil }
    let column = emptyColumn()
    return perform { tree in
      tree.insertColumn(column, into: row, at: index ?? tree.columns(of: row).count)
      return column.children.first.map { .caret($0.block.id, 0) }
    }
  }

  /// Takes a column away; what is written in it goes to the end of the column before it, or for the first one to the start of the next. To take that out too,
  /// `delete` the column.
  @discardableResult
  public mutating func removeColumn(_ column: BlockID) -> EditorSelection? {
    guard tree.type(of: column) == .column, let row = tree.parent(of: column) else { return nil }
    let columns = tree.columns(of: row)
    guard columns.count > 1, let index = columns.firstIndex(of: column) else { return nil }
    let selection = selection
    return perform { tree in
      let neighbor = columns[index > 0 ? index - 1 : 1]
      let written = tree.children(of: column).filter { !tree.isBlankLine($0) }
      tree.move(written, to: index > 0 ? tree.end(of: neighbor) : BlockPosition(parent: neighbor, index: 0))
      let focus = (index > 0 ? tree.children(of: neighbor).last : tree.children(of: neighbor).first).map { tree.focus(on: $0, atEnd: index > 0) }
      tree.remove(column)
      tree.tidy(row)
      return selection.blockIDs.allSatisfy(tree.contains) ? selection : focus ?? .none
    }
  }

  /// Moves the divider after a column by thousandths of the row, once the owner lets go of it.
  @discardableResult
  public mutating func moveDivider(after column: BlockID, by delta: Int) -> EditorSelection? {
    guard tree.type(of: column) == .column, let row = tree.parent(of: column) else { return nil }
    let columns = tree.columns(of: row)
    guard let index = columns.firstIndex(of: column) else { return nil }
    let shares = ColumnShares.shares(of: row, in: tree)
    let moved = ColumnShares.moved(shares, divider: index, by: delta)
    guard moved != shares else { return nil }
    let selection = selection
    return perform { tree in
      tree.setShares(moved, of: columns)
      return selection
    }
  }

  private func emptyColumn() -> BlockBranch { BlockBranch(Block(id: newID(), .column), [BlockBranch(Block(id: newID()))]) }
}

extension BlockTree {
  /// An empty paragraph with nothing nested in it, which holds nothing the owner would miss.
  func isBlankLine(_ id: BlockID) -> Bool { self[id].map { $0.type == .paragraph && $0.text.isEmpty } ?? false && children(of: id).isEmpty }

  mutating func setShares(_ shares: [Int], of columns: [BlockID]) {
    for (id, share) in zip(columns, shares) { update(id) { $0.attributes.columnPermille = share } }
  }

  mutating func insertColumn(_ column: BlockBranch, into row: BlockID, at index: Int) {
    let columns = columns(of: row)
    let shares = ColumnShares.shares(of: row, in: self)
    let isEven = columns.allSatisfy { self[$0]?.attributes.columnPermille == nil }
    let index = min(max(index, 0), columns.count)
    insert([column], at: BlockPosition(parent: row, index: index))
    guard !isEven else { return }
    var weights = shares.map { $0 * columns.count }
    weights.insert(ColumnShares.whole, at: index)
    setShares(ColumnShares.fitted(weights), of: self.columns(of: row))
  }
}
