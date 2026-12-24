/// Branches in reading order, each block with its depth: how text formats write a tree.
struct FlatBranches {
  struct Entry {
    var depth: Int
    var block: Block
  }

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

  /// A block deeper than one level below the one before it goes one level below.
  var branches: [BlockBranch] {
    var levels: [[BlockBranch]] = [[]]
    func close(to depth: Int) {
      while levels.count > depth + 1 {
        let children = levels.removeLast()
        levels[levels.count - 1][levels[levels.count - 1].count - 1].children = children
      }
    }
    for entry in entries {
      let depth = min(max(entry.depth, 0), levels.last?.isEmpty ?? true ? levels.count - 1 : levels.count)
      close(to: depth)
      if depth == levels.count { levels.append([]) }
      levels[depth].append(BlockBranch(entry.block))
    }
    close(to: 0)
    return levels[0]
  }
}
