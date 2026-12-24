/// Where dragged blocks go, seen from the block under the pointer.
public struct DropTarget: Hashable, Sendable {
  public enum Edge: Hashable, Sendable {
    case before
    case after
    /// Nested in it: first when its nested blocks show below it, else last.
    case inside
    /// Beside it, in a column on its left or right.
    case leading
    case trailing
  }

  public var block: BlockID
  public var edge: Edge

  public init(_ block: BlockID, _ edge: Edge) {
    self.block = block
    self.edge = edge
  }
}

/// Where a shown block is drawn, without the blocks nested in it, in points with y growing downwards.
public struct BlockFrame: Hashable, Sendable, Identifiable {
  public var id: BlockID
  public var x: Double
  public var y: Double
  public var width: Double
  public var height: Double

  public init(id: BlockID, x: Double, y: Double, width: Double, height: Double) {
    self.id = id
    self.x = x
    self.y = y
    self.width = width
    self.height = height
  }

  func distance(toY pointer: Double) -> Double { max(y - pointer, pointer - y - height, 0) }
  func distance(toX pointer: Double) -> Double { max(x - pointer, pointer - x - width, 0) }

  func joined(with other: BlockFrame) -> BlockFrame {
    let (left, top) = (min(x, other.x), min(y, other.y))
    return BlockFrame(id: id, x: left, y: top, width: max(x + width, other.x + other.width) - left, height: max(y + height, other.y + other.height) - top)
  }
}

public struct DropMetrics: Hashable, Sendable {
  /// How far a nested block is set in.
  public var indent: Double
  /// How wide the strips at a block's sides are that make a column.
  public var side: Double

  public init(indent: Double = 24, side: Double = 32) {
    self.indent = indent
    self.side = side
  }
}

extension EditorState {
  /// Finds the target under the pointer from the frames of the shown blocks. The upper half of a block is before it, the lower half after it or, further to the
  /// right, inside it; left of a last nested block is after the one it is in. The strip at its right edge, and the one left of the handle, are beside it. Nil
  /// where the dragged blocks cannot go.
  public func dropTarget(x: Double, y: Double, frames: [BlockFrame], dragging ids: [BlockID] = [], metrics: DropMetrics = DropMetrics()) -> DropTarget? {
    let zones = DropZones(tree: tree, folded: folded, metrics: metrics)
    return zones.target(x: x, y: y, frames: frames).flatMap { target in
      ids.isEmpty || canDrop(ids, on: target) ? target : nil
    }
  }

  public func canDrop(_ ids: [BlockID], on target: DropTarget) -> Bool {
    let chosen = tree.outermost(ids)
    guard !chosen.isEmpty, !chosen.contains(where: { $0 == target.block || tree.isInside(target.block, $0) }) else { return false }
    return chosen.allSatisfy { id in tree[id].map { canDrop($0.type, on: target) } ?? false }
  }

  private func canDrop(_ type: StoredChoice<BlockType>, on target: DropTarget) -> Bool {
    if let place = tree.position(of: target, folded: folded) { return tree.allows(type, under: place.parent) }
    guard type.known?.requiredParent == nil, let spot = tree.columnSpot(of: target) else { return false }
    guard case .row(let row, _) = spot else { return true }
    return tree.columns(of: row).count < Self.maximumColumns
  }

  /// Moves blocks to a target. Beside a block they get a column of their own, in the row the block's column is in or in a new one.
  @discardableResult
  public mutating func drop(_ ids: [BlockID], on target: DropTarget) -> EditorSelection? {
    guard canDrop(ids, on: target) else { return nil }
    if let place = tree.position(of: target, folded: folded) { return move(ids, to: place) }
    let chosen = tree.outermost(ids)
    let selection = selection
    let (row, column, other) = (newID(), newID(), newID())
    return perform { tree in
      let parents = Set(chosen.map(tree.parent(of:)))
      guard tree.addColumn(column, on: target, row: row, other: other) else { return nil }
      tree.move(chosen, to: BlockPosition(parent: column, index: 0))
      for parent in tree.known(parents) { tree.tidy(parent) }
      return selection
    }
  }

  /// Puts blocks from elsewhere at a target, under new ids.
  @discardableResult
  public mutating func drop(_ branches: [BlockBranch], on target: DropTarget) -> EditorSelection? {
    if let place = tree.position(of: target, folded: folded) { return insert(renewed(branches), at: place) }
    let inner = fitted(renewed(branches), under: nil)
    guard !inner.isEmpty, inner.allSatisfy({ canDrop($0.block.type, on: target) }) else { return nil }
    let (row, column, other) = (newID(), newID(), newID())
    return perform { tree in
      guard tree.addColumn(column, on: target, row: row, other: other) else { return nil }
      return tree.focus(onLastOf: tree.insert(inner, at: BlockPosition(parent: column, index: 0)))
    }
  }

  func renewed(_ branches: [BlockBranch]) -> [BlockBranch] { BranchCopy.renewed([branches], on: page, newID).first ?? [] }
}

/// What a drop beside a block does: adds a column to a row there is, or puts the block and the dropped ones into a new row.
enum ColumnSpot {
  case row(BlockID, index: Int)
  case around(BlockID, leading: Bool)
}

extension BlockTree {
  /// The place of a target that is not beside a block.
  func position(of target: DropTarget, folded: Set<BlockID>) -> BlockPosition? {
    guard contains(target.block) else { return nil }
    switch target.edge {
    case .before: return position(before: target.block)
    case .after: return position(after: target.block)
    case .inside: return hidesChildren(target.block, folded) ? end(of: target.block) : BlockPosition(parent: target.block, index: 0)
    case .leading, .trailing: return nil
    }
  }

  func columnSpot(of target: DropTarget) -> ColumnSpot? {
    guard target.edge == .leading || target.edge == .trailing, let type = type(of: target.block) else { return nil }
    let isLeading = target.edge == .leading
    if type == .columns { return .row(target.block, index: isLeading ? 0 : children(of: target.block).count) }
    if let column = ([target.block] + ancestors(of: target.block)).first(where: { self.type(of: $0) == .column }), let place = position(of: column), let row = place.parent {
      return .row(row, index: place.index + (isLeading ? 0 : 1))
    }
    return type.requiredParent == nil ? .around(target.block, leading: isLeading) : nil
  }

  mutating func addColumn(_ column: BlockID, on target: DropTarget, row: BlockID, other: BlockID) -> Bool {
    let added = BlockBranch(Block(id: column, .column))
    switch columnSpot(of: target) {
    case .row(let row, let index): insertColumn(added, into: row, at: index)
    case .around(let block, let leading):
      guard let place = position(of: block) else { return false }
      let kept = BlockBranch(Block(id: other, .column))
      insert([BlockBranch(Block(id: row, .columns), leading ? [added, kept] : [kept, added])], at: place)
      move([block], to: BlockPosition(parent: other, index: 0))
    case nil: return false
    }
    return true
  }
}

private struct DropZones {
  let tree: BlockTree
  let folded: Set<BlockID>
  let metrics: DropMetrics

  func target(x: Double, y: Double, frames: [BlockFrame]) -> DropTarget? {
    let frames = frames.filter { tree.contains($0.id) }
    return target(x: x, y: y, frames: frames, column: nil)
  }

  /// Looks among the blocks of one column, or of the page, and goes into a row of columns the pointer is level with.
  private func target(x: Double, y: Double, frames: [BlockFrame], column: BlockID?) -> DropTarget? {
    var own = [BlockFrame]()
    var rows = [BlockID: BlockFrame]()
    var columns = [BlockID: BlockFrame]()
    var inner = [BlockID: [BlockFrame]]()
    for frame in frames {
      let path = [frame.id] + tree.ancestors(of: frame.id)
      let scope = column.flatMap(path.firstIndex(of:)) ?? path.count
      guard let next = path[..<scope].lastIndex(where: { tree.type(of: $0) == .column }), let row = tree.parent(of: path[next]) else {
        own.append(frame)
        continue
      }
      rows[row] = rows[row]?.joined(with: frame) ?? BlockFrame(id: row, x: frame.x, y: frame.y, width: frame.width, height: frame.height)
      columns[path[next]] = columns[path[next]]?.joined(with: frame) ?? BlockFrame(id: path[next], x: frame.x, y: frame.y, width: frame.width, height: frame.height)
      inner[path[next], default: []].append(frame)
    }
    own.removeAll { rows[$0.id] != nil }
    guard let nearest = (own + rows.values).min(by: { ($0.distance(toY: y), $0.y, $0.id) < ($1.distance(toY: y), $1.y, $1.id) }) else { return nil }
    guard let row = rows[nearest.id] else { return target(x: x, y: y, on: nearest) }
    if y < row.y { return DropTarget(row.id, .before) }
    if y > row.y + row.height { return DropTarget(row.id, .after) }
    let parts = tree.children(of: row.id).compactMap { columns[$0] }
    guard let part = parts.min(by: { ($0.distance(toX: x), $0.x) < ($1.distance(toX: x), $1.x) }) else { return nil }
    return target(x: x, y: y, frames: inner[part.id] ?? [], column: part.id)
  }

  private func target(x: Double, y: Double, on frame: BlockFrame) -> DropTarget {
    let id = frame.id
    if x > frame.x + frame.width - metrics.side { return DropTarget(id, .trailing) }
    if x < frame.x - metrics.side, tree.outdentParent(of: id) == nil { return DropTarget(id, .leading) }
    if y < frame.y + frame.height / 2 { return DropTarget(id, .before) }
    let accepts = tree.type(of: id)?.acceptsChildren ?? false
    let showsChildren = !tree.children(of: id).isEmpty && !tree.hidesChildren(id, folded)
    if accepts, showsChildren || x > frame.x + metrics.indent { return DropTarget(id, .inside) }
    var (last, left) = (id, frame.x)
    while x < left - metrics.indent / 2, let parent = tree.outdentParent(of: last), tree.children(of: parent).last == last {
      last = parent
      left -= metrics.indent
    }
    return DropTarget(last, .after)
  }
}
