/// A page's headings in reading order, for its table of contents and an outline beside it.
public struct PageOutline: Hashable, Sendable {
  public struct Entry: Hashable, Sendable, Identifiable {
    public let id: BlockID
    /// 1 to 3.
    public let level: Int
    /// How far to set it in: levels the page skips take no room.
    public let depth: Int
    public let title: String
  }

  public let entries: [Entry]

  public init(of tree: BlockTree) {
    var open = [Int]()
    entries = tree.ordered.compactMap { id in
      guard let block = tree[id], let level = block.type.known?.headingLevel, !block.text.isBlank else { return nil }
      while let last = open.last, last >= level { open.removeLast() }
      let depth = open.count
      open.append(level)
      return Entry(id: id, level: level, depth: depth, title: block.text.plain.split(whereSeparator: \.isWhitespace).joined(separator: " "))
    }
  }
}
