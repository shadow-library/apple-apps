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
  /// The same for the captions and cells of the blocks that have a changed one.
  private(set) var attributeVersions: [BlockID: AttributeVersions]
  private var children: [BlockID?: [BlockID]]
  /// The roots whose own place cannot be used, in the order they are shown after the others. They keep the rank they are stored under until they are moved or
  /// something is put after them.
  private var strays: [BlockID]
  /// The rank and turn of every block that was one of the strays, which it is again once an undo gives it that rank back.
  private var origins: [BlockID: (rank: Rank, turn: Int)]

  public init(_ page: PageID) {
    self.page = page
    placed = [:]
    versions = [:]
    attributeVersions = [:]
    children = [:]
    strays = []
    origins = [:]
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
      if !record.attributeVersions.isEmpty { attributeVersions[record.id] = record.attributeVersions }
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

  /// A block with everything in it. What is nested too deeply stands at the deepest level there is (`FlatBranches.deepest`).
  public func branch(of id: BlockID) -> BlockBranch? { FlatBranches([id], in: self).branches.first }
  public var branches: [BlockBranch] { branches(atMost: FlatBranches.deepest) }
  func branches(atMost deepest: Int) -> [BlockBranch] { FlatBranches(roots, in: self).branches(atMost: deepest) }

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
    let chosen = Set(moved)
    let before = children(of: position.parent).prefix(max(position.index, 0)).count(where: chosen.contains)
    let entries = moved.compactMap { placed[$0] }
    for parent in Set(entries.map(\.parent)) { children[parent]?.removeAll(where: chosen.contains) }
    strays.removeAll(where: chosen.contains)
    let target = BlockPosition(parent: position.parent, index: position.index - before)
    place(moved, at: target) { index, rank in PlacedBlock(entries[index].block, parent: position.parent, rank: rank) }
  }

  /// Takes a block out with everything nested in it.
  public mutating func remove(_ id: BlockID) {
    guard placed[id] != nil else { return }
    let removed = subtree(of: id)
    if let entry = placed[id] { children[entry.parent]?.removeAll { $0 == id } }
    strays.removeAll { $0 == id }
    for id in removed {
      placed[id] = nil
      children[id] = nil
    }
  }

  /// Puts each entry in the place of the block with its id, nil taking the block out.
  mutating func replace(_ entries: [BlockID: PlacedBlock?]) {
    strays.removeAll { id in entries[id].map { $0.map { $0.parent != placed[id]?.parent || $0.rank != placed[id]?.rank } ?? false } ?? false }
    for (id, entry) in entries { placed[id] = entry }
    let known = Set(strays)
    let returning = origins.isEmpty ? [] : entries.keys.filter { id in !known.contains(id) && placed[id]?.parent == nil && placed[id]?.rank == origins[id]?.rank }
    if !returning.isEmpty { strays = (strays + returning).sorted { origins[$0]?.turn ?? 0 < origins[$1]?.turn ?? 0 } }
    arrange()
  }

  mutating func setVersions(_ versions: [BlockID: TextVersion], _ attributeVersions: [BlockID: AttributeVersions]) {
    self.versions = versions
    self.attributeVersions = attributeVersions
  }

  /// Counts the texts of a block as read the way another tree has them.
  mutating func takeVersions(of id: BlockID, from other: BlockTree) {
    versions[id] = other.versions[id]
    attributeVersions[id] = other.attributeVersions[id]
  }

  /// Counts a text as never read, so that writing over it keeps what is stored.
  mutating func forgetVersion(of place: TextPlace) {
    switch place {
    case .text(let id): versions[id] = TextVersion()
    case .caption(let id): attributeVersions[id, default: AttributeVersions()][.caption] = TextVersion()
    case .cell(let id, let column): attributeVersions[id, default: AttributeVersions()][.cell(column: column)] = TextVersion()
    }
  }

  /// Counts what a save wrote as seen.
  mutating func take(_ receipt: CommitReceipt) {
    versions.merge(receipt.versions) { $1 }
    for (id, written) in receipt.attributeVersions { attributeVersions[id, default: AttributeVersions()].merge(written) }
  }

  @discardableResult
  private mutating func place(_ ids: [BlockID], at position: BlockPosition, _ entry: (Int, Rank) -> PlacedBlock) -> [BlockID] {
    var siblings = children(of: position.parent)
    let index = min(max(position.index, 0), siblings.count)
    if position.parent == nil { settleStrays(before: index) }
    let ranked = position.parent == nil ? siblings.dropLast(strays.count) : siblings[...]
    // A stray needs another rank than the one it is stored under, or nothing would be written for it.
    let taken = position.parent == nil ? ids.map { origins[$0]?.rank } : []
    let plan = RankPlan(inserting: ids.count + taken.count { $0 != nil }, at: index, in: ranked.compactMap { id in placed[id].map { (id: id, rank: $0.rank) } })
    var ranks = plan.inserted[...]
    for (offset, id) in ids.enumerated() {
      if let rank = taken.isEmpty ? nil : taken[offset], ranks.first == rank { ranks.removeFirst() }
      placed[id] = entry(offset, ranks.removeFirst())
    }
    for (id, rank) in plan.shifted { placed[id]?.rank = rank }
    siblings.insert(contentsOf: ids, at: index)
    children[position.parent] = siblings
    return ids
  }

  /// Gives the strays before an index the place they are shown at, so that what is put after them stays there.
  private mutating func settleStrays(before index: Int) {
    let ordered = roots.dropLast(strays.count)
    let settled = strays.prefix(max(index - ordered.count, 0))
    let last = (settled + ordered.suffix(1)).compactMap { placed[$0]?.rank }.max()
    let ranks = Rank.between(last, nil, count: settled.count) ?? []
    guard !settled.isEmpty, ranks.count == settled.count else { return }
    for (id, rank) in zip(settled, ranks) { placed[id]?.rank = rank }
    strays.removeFirst(settled.count)
  }

  private mutating func arrange() {
    strays.removeAll { id in placed[id].map { $0.parent != nil } ?? true }
    let known = Set(strays)
    var groups = [BlockID?: [BlockID]]()
    var lost = [BlockID]()
    for (id, entry) in placed where !known.contains(id) {
      if let parent = entry.parent, placed[parent] == nil { lost.append(id) } else { groups[entry.parent, default: []].append(id) }
    }
    let order = placed.mapValues(\.rank)
    let precedes: (BlockID, BlockID) -> Bool = { first, second in
      guard let left = order[first], let right = order[second], left != right else { return first < second }
      return left < right
    }
    for key in groups.keys { groups[key]?.sort(by: precedes) }
    strays += lost.sorted(by: precedes)
    for id in lost { placed[id]?.parent = nil }
    if !strays.isEmpty { groups[nil, default: []] += strays }
    children = groups
    var reached = Set(ordered)
    while reached.count < placed.count, let start = placed.keys.filter({ !reached.contains($0) }).min() {
      if let parent = placed[start]?.parent { children[parent]?.removeAll { $0 == start } }
      children[nil, default: []].append(start)
      strays.append(start)
      placed[start]?.parent = nil
      reached.formUnion(subtree(of: start))
    }
    for id in strays where origins[id] == nil { origins[id] = placed[id].map { ($0.rank, origins.count) } }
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
