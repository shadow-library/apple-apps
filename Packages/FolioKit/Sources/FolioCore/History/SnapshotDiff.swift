/// What happened to one block between two trees.
public struct BlockChange: Equatable, Sendable, Identifiable {
  public struct Parts: OptionSet, Hashable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
      self.rawValue = rawValue
    }

    /// Its text, caption or table cells.
    public static let words = Parts(rawValue: 1 << 0)
    /// Only marks, colours or links of its text.
    public static let styles = Parts(rawValue: 1 << 1)
    public static let type = Parts(rawValue: 1 << 2)
    /// Whether it is ticked off.
    public static let check = Parts(rawValue: 1 << 3)
    /// Anything else: a colour, a file, a width.
    public static let settings = Parts(rawValue: 1 << 4)
  }

  public enum Kind: Hashable, Sendable {
    case same
    case added
    case removed
    case changed
    /// It stands elsewhere and is otherwise the same. A block that moved and changed is `changed`, with `isMoved` set.
    case moved
  }

  public let id: BlockID
  /// How many blocks it is nested in, where the list shows it.
  public let depth: Int
  /// Nil for a block that was added.
  public let before: Block?
  /// Nil for a block that was removed.
  public let after: Block?
  public let isMoved: Bool
  public let parts: Parts
  public let text: TextDiff
  public let caption: TextDiff
  /// A table row's cells that differ, by column id.
  public let cells: [String: TextDiff]

  public var kind: Kind {
    if before == nil { return .added }
    if after == nil { return .removed }
    if !parts.isEmpty { return .changed }
    return isMoved ? .moved : .same
  }

  init(id: BlockID, depth: Int, before: Block?, after: Block?, isMoved: Bool) {
    self.id = id
    self.depth = depth
    self.before = before
    self.after = after
    self.isMoved = isMoved
    text = TextDiff(from: before?.text ?? .empty, to: after?.text ?? .empty)
    caption = TextDiff(from: before?.attributes.caption ?? .empty, to: after?.attributes.caption ?? .empty)
    let (old, new) = (before?.attributes.cells ?? [:], after?.attributes.cells ?? [:])
    var cells = [String: TextDiff]()
    for column in Set(old.keys).union(new.keys) where old[column] != new[column] { cells[column] = TextDiff(from: old[column] ?? .empty, to: new[column] ?? .empty) }
    self.cells = cells
    guard let before, let after, before != after else {
      parts = []
      return
    }
    var parts = Parts()
    let texts = [text, caption] + cells.values
    if texts.contains(where: \.addsOrRemoves) { parts.insert(.words) } else if texts.contains(where: \.isRestyled) { parts.insert(.styles) }
    if before.type != after.type { parts.insert(.type) }
    if before.isChecked != after.isChecked { parts.insert(.check) }
    if Self.settings(before) != Self.settings(after) { parts.insert(.settings) }
    self.parts = parts
  }

  private static func settings(_ block: Block) -> BlockAttributes {
    var attributes = block.attributes
    attributes.members[AttributeMember.caption] = nil
    attributes.members[AttributeMember.cells] = nil
    return attributes
  }
}

/// The blocks of two trees as one list in reading order: the newer tree's, with each removed block where it was. For one column, show it as it is; for two, show
/// `before` on one side and `after` on the other, and what lines up is the same block.
public struct TreeDiff: Equatable, Sendable {
  /// For an app that has a `BlockChange` of its own.
  public typealias Change = BlockChange

  public let blocks: [BlockChange]

  public init(from old: BlockTree, to new: BlockTree) {
    var changes = [BlockChange]()
    var stack: [(id: BlockID, depth: Int, isMoved: Bool)] = Self.children(of: nil, old, new).reversed().map { ($0.id, 0, $0.isMoved) }
    while let next = stack.popLast() {
      changes.append(BlockChange(id: next.id, depth: next.depth, before: old[next.id], after: new[next.id], isMoved: next.isMoved))
      stack += Self.children(of: next.id, old, new).reversed().map { ($0.id, next.depth + 1, $0.isMoved) }
    }
    blocks = changes
  }

  public var isSame: Bool { blocks.allSatisfy { $0.kind == .same } }
  public func count(_ kind: BlockChange.Kind) -> Int { blocks.count { $0.kind == kind } }

  public enum Section: Equatable, Sendable, Identifiable {
    case shown([BlockChange])
    /// Blocks nothing happened to, away from any change.
    case folded([BlockChange])

    public var id: BlockID? {
      switch self {
      case .shown(let blocks), .folded(let blocks): blocks.first?.id
      }
    }
  }

  /// The list with long unchanged stretches folded, `context` blocks staying around each change.
  public func sections(context: Int = 2) -> [Section] {
    var isShown = [Bool](repeating: false, count: blocks.count)
    for (index, block) in blocks.enumerated() where block.kind != .same {
      for near in max(index - context, 0)...min(index + context, blocks.count - 1) { isShown[near] = true }
    }
    var sections = [Section]()
    var start = 0
    for index in 1..<max(blocks.count + 1, 1) where index == blocks.count || isShown[index] != isShown[start] {
      let part = Array(blocks[start..<index])
      // Folding a single block would take as much room as showing it.
      sections.append(isShown[start] || part.count == 1 ? .shown(part) : .folded(part))
      start = index
    }
    return sections
  }

  /// The newer tree's children of a block, and between them the ones that were removed, each after the sibling it stood behind.
  private static func children(of parent: BlockID?, _ old: BlockTree, _ new: BlockTree) -> [(id: BlockID, isMoved: Bool)] {
    let (before, after) = (old.children(of: parent), new.children(of: parent))
    let places = Dictionary(uniqueKeysWithValues: before.enumerated().map { ($1, $0) })
    let stayed = after.filter { places[$0] != nil }
    let inOrder = Set(longestRise(stayed.compactMap { places[$0] }).map { stayed[$0] })
    var removed = [BlockID?: [BlockID]]()
    var behind: BlockID?
    for id in before {
      if !new.contains(id) { removed[behind, default: []].append(id) } else if inOrder.contains(id) { behind = id }
    }
    var children = (removed[nil] ?? []).map { (id: $0, isMoved: false) }
    for id in after {
      children.append((id, old.contains(id) && !inOrder.contains(id)))
      children += (removed[id] ?? []).map { ($0, false) }
    }
    return children
  }

  /// The indexes of a longest strictly rising part: the fewest blocks count as moved when these count as having stayed.
  static func longestRise(_ values: [Int]) -> [Int] {
    var tails = [Int]()
    var previous = [Int?](repeating: nil, count: values.count)
    for (index, value) in values.enumerated() {
      var (low, high) = (0, tails.count)
      while low < high {
        let middle = (low + high) / 2
        if values[tails[middle]] < value { low = middle + 1 } else { high = middle }
      }
      if low > 0 { previous[index] = tails[low - 1] }
      if low == tails.count { tails.append(index) } else { tails[low] = index }
    }
    var rise = [Int]()
    var next = tails.last
    while let index = next {
      rise.append(index)
      next = previous[index]
    }
    return rise.reversed()
  }
}

/// A property, a choice or a view of a database that came, went or changed.
public struct DefinitionChange: Equatable, Sendable {
  public enum Subject: Hashable, Sendable {
    case property(PropertyID)
    case option(OptionID)
    case view(ViewID)
  }

  public let subject: Subject
  /// Its newer name, or the last one it had.
  public let name: String
  /// Never `same`; `moved` is one that only stands elsewhere among the others.
  public let kind: BlockChange.Kind
}

public struct CellChange: Equatable, Sendable {
  public let property: PropertyID
  public let before: CellValue?
  public let after: CellValue?

  public init(property: PropertyID, before: CellValue?, after: CellValue?) {
    self.property = property
    self.before = before
    self.after = after
  }
}

/// What changed between two snapshots of a page.
public struct SnapshotDiff: Equatable, Sendable {
  public enum Field: Hashable, Sendable, CaseIterable {
    case icon
    case cover
    case layout
    case tags
  }

  public let title: TextDiff
  public let summary: TextDiff
  /// What else changed about the page itself.
  public let fields: Set<Field>
  public let tree: TreeDiff
  /// A row's values that differ; empty unless the page was a row in both.
  public let cells: [CellChange]
  public let definitions: [DefinitionChange]

  public init(from old: PageSnapshot, to new: PageSnapshot) {
    title = TextDiff(from: RichText(old.title), to: RichText(new.title))
    summary = TextDiff(from: RichText(old.summary), to: RichText(new.summary))
    var fields = Set<Field>()
    if old.keptIcon != new.keptIcon { fields.insert(.icon) }
    if old.keptCover != new.keptCover { fields.insert(.cover) }
    if old.layout != new.layout { fields.insert(.layout) }
    if old.tags != new.tags { fields.insert(.tags) }
    self.fields = fields
    tree = TreeDiff(from: old.blocks, to: new.blocks)
    if let before = old.cells, let after = new.cells {
      cells = Set(before.keys).union(after.keys).sorted().filter { before[$0] != after[$0] }.map { CellChange(property: $0, before: before[$0], after: after[$0]) }
    } else {
      cells = []
    }
    let (before, after) = (old.database ?? DatabaseContent(), new.database ?? DatabaseContent())
    definitions =
      Self.changes(before.properties, after.properties, \.name, \.rank) { .property($0) } + Self.changes(before.options, after.options, \.name, \.rank) { .option($0) }
      + Self.changes(before.views, after.views, \.name, \.rank) { .view($0) }
  }

  public var isSame: Bool { title.isSame && summary.isSame && fields.isEmpty && tree.isSame && cells.isEmpty && definitions.isEmpty }

  private static func changes<Record: IdentifiedFolioRecord>(
    _ old: [Record], _ new: [Record], _ name: KeyPath<Record, String>, _ rank: WritableKeyPath<Record, Rank>, _ subject: (Record.ID) -> DefinitionChange.Subject
  ) -> [DefinitionChange] {
    let (before, after) = (Dictionary(old.map { ($0.id, $0) }) { first, _ in first }, Set(new.map(\.id)))
    let places = Dictionary(old.enumerated().map { ($1.id, $0) }) { first, _ in first }
    let stayed = new.filter { before[$0.id] != nil }
    let inOrder = Set(TreeDiff.longestRise(stayed.compactMap { places[$0.id] }).map { stayed[$0].id })
    var changes = [DefinitionChange]()
    for record in new {
      guard var was = before[record.id] else {
        changes.append(DefinitionChange(subject: subject(record.id), name: record[keyPath: name], kind: .added))
        continue
      }
      was[keyPath: rank] = record[keyPath: rank]
      if was != record {
        changes.append(DefinitionChange(subject: subject(record.id), name: record[keyPath: name], kind: .changed))
      } else if !inOrder.contains(record.id) {
        changes.append(DefinitionChange(subject: subject(record.id), name: record[keyPath: name], kind: .moved))
      }
    }
    for record in old where !after.contains(record.id) { changes.append(DefinitionChange(subject: subject(record.id), name: record[keyPath: name], kind: .removed)) }
    return changes
  }
}
