import ShadowCore

/// What a block holds, whatever page it is on.
public struct Block: Hashable, Sendable, Identifiable {
  public let id: BlockID
  public var type: StoredChoice<BlockType>
  public var text: RichText
  public var attributes: BlockAttributes
  public var isChecked: Bool

  public init(
    id: BlockID = .new(), _ type: BlockType = .paragraph, _ text: RichText = .empty, attributes: BlockAttributes = BlockAttributes(), isChecked: Bool = false
  ) {
    self.init(id: id, type: .known(type), text: text, attributes: attributes, isChecked: isChecked)
  }

  public init(id: BlockID, type: StoredChoice<BlockType>, text: RichText, attributes: BlockAttributes, isChecked: Bool) {
    self.id = id
    self.type = type
    self.text = text
    self.attributes = attributes
    self.isChecked = isChecked
  }

  /// The same content under another id.
  public func copy(id: BlockID) -> Block { Block(id: id, type: type, text: text, attributes: attributes, isChecked: isChecked) }
}

public struct PlacedBlock: Hashable, Sendable {
  public var block: Block
  public var parent: BlockID?
  public var rank: Rank

  public init(_ block: Block, parent: BlockID?, rank: Rank) {
    self.block = block
    self.parent = parent
    self.rank = rank
  }
}

/// A place among a parent's children; no parent is the page itself.
public struct BlockPosition: Hashable, Sendable {
  public var parent: BlockID?
  public var index: Int

  public init(parent: BlockID? = nil, index: Int) {
    self.parent = parent
    self.index = index
  }
}

/// A block with everything nested in it, as it is put into a page.
public struct BlockBranch: Hashable, Sendable {
  public var block: Block
  public var children: [BlockBranch]

  public init(_ block: Block, _ children: [BlockBranch] = []) {
    self.block = block
    self.children = children
  }
}

/// A page's blocks as a tree, with the ranks they are stored under. Reading never fails: a block whose parent is gone, or that a loop of moves cut off, is shown at
/// the end of the page, the same way on every device, and nothing is written until the owner edits.
public struct BlockTree: Sendable {
  public let page: PageID
  public private(set) var placed: [BlockID: PlacedBlock]
  /// The version each text was read with, for telling an edit made beside it from one made after it.
  public private(set) var versions: [BlockID: TextVersion]
  private var children: [BlockID?: [BlockID]]

  public init(_ page: PageID) {
    self.page = page
    placed = [:]
    versions = [:]
    children = [:]
  }

  public init(_ page: PageID, _ branches: [BlockBranch]) {
    self.init(page)
    insert(branches, at: BlockPosition(index: 0))
  }

  init(records: [BlockRecord], of page: PageID) {
    self.init(page)
    for record in records {
      placed[record.id] = PlacedBlock(
        Block(id: record.id, type: record.type, text: record.text?.text ?? .empty, attributes: record.attributes, isChecked: record.isChecked), parent: record.place.parent,
        rank: record.place.rank)
      if let version = record.text?.version { versions[record.id] = version }
    }
    arrange()
  }

  public var isEmpty: Bool { placed.isEmpty }
  public var count: Int { placed.count }
  public var roots: [BlockID] { children[nil] ?? [] }

  public subscript(id: BlockID) -> Block? { placed[id]?.block }
  public func contains(_ id: BlockID) -> Bool { placed[id] != nil }
  public func children(of id: BlockID?) -> [BlockID] { children[id] ?? [] }
  public func parent(of id: BlockID) -> BlockID? { placed[id]?.parent }

  public func position(of id: BlockID) -> BlockPosition? {
    guard let entry = placed[id], let index = children(of: entry.parent).firstIndex(of: id) else { return nil }
    return BlockPosition(parent: entry.parent, index: index)
  }

  /// The blocks a block is inside, nearest first.
  public func ancestors(of id: BlockID) -> [BlockID] {
    var path = [BlockID]()
    var next = placed[id]?.parent
    while let current = next {
      path.append(current)
      next = placed[current]?.parent
    }
    return path
  }

  public func isInside(_ id: BlockID, _ ancestor: BlockID) -> Bool { ancestors(of: id).contains(ancestor) }

  /// Every block in reading order, each before what is nested in it.
  public var ordered: [BlockID] { roots.flatMap(subtree(of:)) }

  /// A block and everything nested in it, in reading order.
  public func subtree(of id: BlockID) -> [BlockID] {
    var result = [BlockID]()
    var stack = [id]
    while let next = stack.popLast() {
      result.append(next)
      stack.append(contentsOf: children(of: next).reversed())
    }
    return result
  }

  public func branch(of id: BlockID) -> BlockBranch? { self[id].map { block in BlockBranch(block, children(of: id).compactMap(branch(of:))) } }
  public var branches: [BlockBranch] { roots.compactMap(branch(of:)) }

  // Every change goes through these; an edit is made of them.

  public mutating func update(_ id: BlockID, _ change: (inout Block) -> Void) {
    guard var entry = placed[id] else { return }
    change(&entry.block)
    placed[id] = entry
  }

  @discardableResult
  public mutating func insert(_ branches: [BlockBranch], at position: BlockPosition) -> [BlockID] {
    let branches = branches.filter { placed[$0.block.id] == nil }
    let ids = place(branches.map(\.block.id), at: position) { index, rank in PlacedBlock(branches[index].block, parent: position.parent, rank: rank) }
    for branch in branches { insert(branch.children, at: BlockPosition(parent: branch.block.id, index: 0)) }
    return ids
  }

  /// Moves blocks, in the order given, with what is nested in them. The index counts the target's children before the move. A block never goes inside itself.
  public mutating func move(_ ids: [BlockID], to position: BlockPosition) {
    let moved = ids.filter { id in placed[id] != nil && position.parent.map { $0 != id && !isInside($0, id) } ?? true }
    guard !moved.isEmpty else { return }
    let before = children(of: position.parent).prefix(max(position.index, 0)).count { moved.contains($0) }
    let entries = moved.compactMap { placed[$0] }
    for id in moved { detach(id) }
    let target = BlockPosition(parent: position.parent, index: position.index - before)
    place(moved, at: target) { index, rank in PlacedBlock(entries[index].block, parent: position.parent, rank: rank) }
  }

  /// Takes a block out with everything nested in it.
  public mutating func remove(_ id: BlockID) {
    guard placed[id] != nil else { return }
    let removed = subtree(of: id)
    detach(id)
    for id in removed {
      placed[id] = nil
      children[id] = nil
    }
  }

  /// Puts each entry in the place of the block with its id, nil taking the block out.
  mutating func replace(_ entries: [BlockID: PlacedBlock?]) {
    for (id, entry) in entries { placed[id] = entry }
    arrange()
  }

  mutating func setVersions(_ versions: [BlockID: TextVersion]) { self.versions = versions }

  private mutating func detach(_ id: BlockID) {
    guard let entry = placed[id] else { return }
    children[entry.parent]?.removeAll { $0 == id }
  }

  @discardableResult
  private mutating func place(_ ids: [BlockID], at position: BlockPosition, _ entry: (Int, Rank) -> PlacedBlock) -> [BlockID] {
    var siblings = children(of: position.parent)
    let index = min(max(position.index, 0), siblings.count)
    let plan = RankPlan(inserting: ids.count, at: index, in: siblings.compactMap { id in placed[id].map { (id: id, rank: $0.rank) } })
    for (offset, id) in ids.enumerated() { placed[id] = entry(offset, plan.inserted[offset]) }
    for (id, rank) in plan.shifted { placed[id]?.rank = rank }
    siblings.insert(contentsOf: ids, at: index)
    children[position.parent] = siblings
    return ids
  }

  private mutating func arrange() {
    var groups = [BlockID?: [BlockID]]()
    for (id, entry) in placed { groups[entry.parent.flatMap { placed[$0] == nil ? nil : $0 }, default: []].append(id) }
    let lost = Set(placed.filter { entry in entry.value.parent.map { placed[$0] == nil } ?? false }.keys)
    let order = placed.mapValues(\.rank)
    let precedes: (BlockID, BlockID) -> Bool = { first, second in
      guard let left = order[first], let right = order[second], left != right else { return first < second }
      return left < right
    }
    for key in groups.keys { groups[key]?.sort { lost.contains($0) == lost.contains($1) ? precedes($0, $1) : lost.contains($1) } }
    children = groups
    var reached = Set(ordered)
    while reached.count < placed.count, let start = placed.keys.filter({ !reached.contains($0) }).min() {
      if let parent = placed[start]?.parent { children[parent]?.removeAll { $0 == start } }
      children[nil, default: []].append(start)
      placed[start]?.parent = nil
      reached.formUnion(subtree(of: start))
    }
    for id in lost { placed[id]?.parent = nil }
  }
}

extension BlockTree: Hashable {
  /// Two trees are equal when they hold the same blocks in the same places; how they were read is not compared.
  public static func == (lhs: BlockTree, rhs: BlockTree) -> Bool { lhs.page == rhs.page && lhs.placed == rhs.placed }

  public func hash(into hasher: inout Hasher) {
    hasher.combine(page)
    hasher.combine(placed)
  }
}
