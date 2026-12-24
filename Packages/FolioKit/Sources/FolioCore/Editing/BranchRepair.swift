import ShadowCore

/// Makes blocks from elsewhere, such as the clipboard or an import, stand where they are put: nothing is dropped, only nested differently.
struct BranchRepair {
  let newID: () -> BlockID

  func mended(_ branches: [BlockBranch], under parent: BlockType?) -> [BlockBranch] {
    switch parent {
    case .columns: columns(from: branches)
    case .table where branches.allSatisfy({ $0.block.type == .tableRow && $0.children.isEmpty }): branches
    default: lines(from: branches)
    }
  }

  private func lines(from branches: [BlockBranch]) -> [BlockBranch] {
    var result = [BlockBranch]()
    var rows = [BlockBranch]()
    func closeTable() {
      guard !rows.isEmpty else { return }
      result += table(Block(id: newID(), .table), rows)
      rows = []
    }
    for branch in branches {
      if branch.block.type == .tableRow {
        rows.append(branch)
        continue
      }
      closeTable()
      guard let type = branch.block.type.known else {
        result.append(branch)
        continue
      }
      switch type {
      case .column: result += lines(from: branch.children)
      case .columns:
        let columns = columns(from: branch.children)
        if columns.count > 1 { result.append(BlockBranch(branch.block, columns)) } else { result += columns.flatMap(\.children) }
      case .table:
        result += table(branch.block, branch.children.filter { $0.block.type == .tableRow })
        result += lines(from: branch.children.filter { $0.block.type != .tableRow })
      case _ where type.acceptsChildren: result.append(BlockBranch(branch.block, lines(from: branch.children)))
      default:
        result.append(BlockBranch(branch.block))
        result += lines(from: branch.children)
      }
    }
    closeTable()
    return result
  }

  /// Blocks between columns become a column of their own, and an empty column gets a line to type in.
  private func columns(from branches: [BlockBranch]) -> [BlockBranch] {
    var result = [BlockBranch]()
    var loose = [BlockBranch]()
    func closeColumn() {
      let inner = lines(from: loose)
      if !inner.isEmpty { result.append(BlockBranch(Block(id: newID(), .column), inner)) }
      loose = []
    }
    for branch in branches {
      guard branch.block.type == .column else {
        loose.append(branch)
        continue
      }
      closeColumn()
      let inner = lines(from: branch.children)
      result.append(BlockBranch(branch.block, inner.isEmpty ? [BlockBranch(Block(id: newID()))] : inner))
    }
    closeColumn()
    return result
  }

  /// A table with at least one row and column, and after it what was nested in its rows.
  private func table(_ block: Block, _ rows: [BlockBranch]) -> [BlockBranch] {
    var block = block
    if block.attributes.tableColumns.isEmpty {
      let named = Set(rows.flatMap { $0.block.attributes.cells.keys }).sorted()
      block.attributes.tableColumns = (named.isEmpty ? [TableColumn.newID(newID())] : named).map { TableColumn(id: $0) }
    }
    let inner = rows.isEmpty ? [BlockBranch(Block(id: newID(), .tableRow))] : rows.map { BlockBranch($0.block) }
    return [BlockBranch(block, inner)] + lines(from: rows.flatMap(\.children))
  }
}

enum BranchCopy {
  /// The same blocks under new ids, links from one to another following. Each group is a list of its own; a link between groups follows too.
  static func renewed(_ groups: [[BlockBranch]], on page: PageID, _ newID: () -> BlockID) -> [[BlockBranch]] {
    var ids = [BlockID: BlockID]()
    func collect(_ branch: BlockBranch) {
      ids[branch.block.id] = newID()
      branch.children.forEach(collect)
    }
    for group in groups { group.forEach(collect) }
    return groups.map { $0.map { relinked($0, ids, on: page) } }
  }

  /// New ids only where a block's own is taken, in the page or among the blocks.
  static func freed(_ branches: [BlockBranch], in tree: BlockTree, _ newID: () -> BlockID) -> [BlockBranch] {
    var seen = Set<BlockID>()
    func free(_ branch: BlockBranch) -> BlockBranch {
      let id = branch.block.id
      let isFree = !tree.contains(id) && seen.insert(id).inserted
      return BlockBranch(isFree ? branch.block : branch.block.copy(id: newID()), branch.children.map(free))
    }
    return branches.map(free)
  }

  private static func relinked(_ branch: BlockBranch, _ ids: [BlockID: BlockID], on page: PageID) -> BlockBranch {
    let follow: (InlineTarget) -> InlineTarget? = { target in
      guard case .block(_, let id) = target, let copy = ids[id] else { return target }
      return .block(page, copy)
    }
    var block = branch.block.copy(id: ids[branch.block.id] ?? branch.block.id)
    block.text = block.text.mappingTargets(follow)
    if !block.attributes.caption.isEmpty { block.attributes.caption = block.attributes.caption.mappingTargets(follow) }
    let cells = block.attributes.cells
    if cells.values.contains(where: { !$0.targets.isEmpty }) { block.attributes.cells = cells.mapValues { $0.mappingTargets(follow) } }
    return BlockBranch(block, branch.children.map { relinked($0, ids, on: page) })
  }
}
