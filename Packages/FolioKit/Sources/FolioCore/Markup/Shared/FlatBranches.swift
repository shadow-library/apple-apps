/// Branches in reading order, each block with its depth: how text formats write a tree.
struct FlatBranches {
  struct Entry {
    var depth: Int
    var block: Block
  }

  /// Deeper than anyone nests blocks. What is stored or read from elsewhere can say anything, and what goes over branches calls itself for every level, on the 512 KB
  /// stack of a worker thread. So all branches are made here or by a reader that keeps to the same depth.
  static let deepest = MarkupLimits.depth

  var entries = [Entry]()

  init() {}

  init(_ branches: [BlockBranch]) {
    var open = [branches[...]]
    while let branch = open.last?.first {
      open[open.count - 1].removeFirst()
      entries.append(Entry(depth: open.count - 1, block: branch.block))
      open.append(branch.children[...])
      while open.last?.isEmpty ?? false { open.removeLast() }
    }
  }

  /// The blocks of a tree under the given ones, those included.
  init(_ ids: [BlockID], in tree: BlockTree) {
    var open = ids.reversed().map { (id: $0, depth: 0) }
    while let (id, depth) = open.popLast() {
      guard let block = tree[id] else { continue }
      entries.append(Entry(depth: depth, block: block))
      open += tree.children(of: id).reversed().map { (id: $0, depth: depth + 1) }
    }
  }

  /// A block deeper than one level below the one before it goes one level below, and one deeper than the deepest level beside its parent.
  var branches: [BlockBranch] { branches(atMost: Self.deepest) }

  func branches(atMost deepest: Int) -> [BlockBranch] {
    var levels: [[BlockBranch]] = [[]]
    func close(to depth: Int) {
      while levels.count > depth + 1 {
        let children = levels.removeLast()
        levels[levels.count - 1][levels[levels.count - 1].count - 1].children = children
      }
    }
    for entry in entries {
      let depth = min(max(entry.depth, 0), levels.last?.isEmpty ?? true ? levels.count - 1 : levels.count, max(deepest, 0))
      close(to: depth)
      if depth == levels.count { levels.append([]) }
      levels[depth].append(BlockBranch(entry.block))
    }
    close(to: 0)
    return levels[0]
  }
}
