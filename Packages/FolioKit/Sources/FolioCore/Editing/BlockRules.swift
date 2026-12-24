import ShadowCore

extension Block {
  /// Whether it can hide what is nested in it.
  public var isFoldable: Bool { type == .toggle || (type.known?.isHeading ?? false && attributes.isToggleable) }
}

// What may be nested in what, and the changes of structure every command is made of. Each keeps the rules when the tree kept them before.

extension BlockTree {
  func type(of id: BlockID) -> BlockType? { self[id]?.type.known }

  /// Whether a block can be put directly under a parent; no parent is the page.
  func allows(_ type: StoredChoice<BlockType>, under parent: BlockID?) -> Bool {
    if let required = type.known?.requiredParent { return parent.flatMap(self.type(of:)) == required }
    guard let parent else { return true }
    return self.type(of: parent)?.acceptsChildren ?? false
  }

  func hidesChildren(_ id: BlockID, _ folded: Set<BlockID>) -> Bool { folded.contains(id) && self[id]?.isFoldable ?? false }

  func inReadingOrder(_ ids: Set<BlockID>) -> [BlockID] { ids.count > 1 ? ordered.filter(ids.contains) : Array(ids) }

  /// The blocks not inside another one of them, in reading order: what a command on a selection acts on.
  func outermost(_ ids: [BlockID]) -> [BlockID] {
    let chosen = Set(ids.filter(contains))
    return inReadingOrder(chosen.count > 1 ? chosen.filter { id in !ancestors(of: id).contains(where: chosen.contains) } : chosen)
  }

  /// The blocks in groups of neighbours under one parent.
  func runs(of ids: [BlockID]) -> [[BlockID]] {
    let chosen = Set(ids)
    var seen = Set<BlockID?>()
    var runs = [[BlockID]]()
    for parent in ids.map(parent(of:)) where seen.insert(parent).inserted {
      var run = [BlockID]()
      for child in children(of: parent) {
        if chosen.contains(child) {
          run.append(child)
        } else if !run.isEmpty {
          runs.append(run)
          run = []
        }
      }
      if !run.isEmpty { runs.append(run) }
    }
    return runs
  }

  func position(before id: BlockID) -> BlockPosition? { position(of: id) }

  func position(after id: BlockID) -> BlockPosition? { position(of: id).map { BlockPosition(parent: $0.parent, index: $0.index + 1) } }

  func end(of parent: BlockID?) -> BlockPosition { BlockPosition(parent: parent, index: children(of: parent).count) }

  /// The parent a block leaves when it is outdented; a column and a template's condition are left only by moving.
  func outdentParent(of id: BlockID) -> BlockID? {
    guard let block = self[id], block.type.known?.requiredParent == nil, let parent = parent(of: id), type(of: parent)?.hasText ?? true else { return nil }
    return allows(block.type, under: self.parent(of: parent)) ? parent : nil
  }

  mutating func removeAll(_ ids: [BlockID]) {
    guard ids.count > 1 else {
      for id in ids { remove(id) }
      return
    }
    var gone = [BlockID: PlacedBlock?]()
    for id in ids.flatMap(subtree(of:)) { gone[id] = .some(nil) }
    replace(gone)
  }

  /// Moves neighbours under the block before them, which is returned; nil when there is none that takes them.
  mutating func indent(_ run: [BlockID]) -> BlockID? {
    guard let first = run.first, let position = position(of: first), position.index > 0 else { return nil }
    let target = children(of: position.parent)[position.index - 1]
    guard run.allSatisfy({ self[$0].map { allows($0.type, under: target) } ?? false }) else { return nil }
    move(run, to: end(of: target))
    return target
  }

  /// Moves neighbours out of their parent, right after it. What follows them under the parent goes along so that it is still read after them: into the last of
  /// them, or beside it when it takes no children.
  mutating func outdent(_ run: [BlockID]) -> Bool {
    guard let first = run.first, let last = run.last, let parent = outdentParent(of: first), run.allSatisfy({ outdentParent(of: $0) != nil }),
      let end = position(of: last), let target = position(after: parent)
    else { return false }
    let following = Array(children(of: parent).dropFirst(end.index + 1))
    let nested = type(of: last)?.acceptsChildren ?? false
    move(nested ? run : run + following, to: target)
    if nested { move(following, to: self.end(of: last)) }
    return true
  }

  /// Turns a line into another kind of line. Code keeps only the words, and what cannot stay nested follows the block.
  mutating func turn(_ id: BlockID, into type: BlockType, toggleable: Bool = false) {
    update(id) { block in
      block.type = .known(type)
      if type.isHeading, block.attributes.isToggleable != toggleable { block.attributes.isToggleable = toggleable }
      if type == .code { block.text = block.text.unstyled }
    }
    releaseChildren(of: id)
  }

  mutating func releaseChildren(of id: BlockID) {
    let nested = children(of: id)
    guard !nested.isEmpty, let type = type(of: id), !type.acceptsChildren, let position = position(after: id) else { return }
    move(nested.filter { child in self[child].map { allows($0.type, under: position.parent) } ?? false }, to: position)
  }

  /// Appends a line's text to another one and takes the line out. What was nested in it keeps its depth where it can, and its place in reading order.
  mutating func join(_ second: BlockID, into first: BlockID, folded: Set<BlockID>) {
    guard let text = self[second]?.text, let position = position(of: second) else { return }
    let nested = children(of: second)
    if !nested.isEmpty {
      let previous = position.index > 0 ? children(of: position.parent)[position.index - 1] : nil
      if let previous, type(of: previous)?.acceptsChildren ?? false, !hidesChildren(previous, folded) {
        move(nested, to: end(of: previous))
      } else {
        move(nested, to: position)
      }
    }
    if let head = self[first]?.text, !text.isEmpty { setText(head + text, at: .text(first)) }
    remove(second)
  }

  /// Takes away what is left empty where blocks were taken out: a column, a table without rows, and a row of columns that has one column left, whose blocks take
  /// its place.
  mutating func tidy(_ parent: BlockID?) {
    guard let parent, let type = type(of: parent) else { return }
    let inner = children(of: parent)
    switch type {
    case .column, .table:
      if type == .table, !inner.contains(where: { self.type(of: $0) == .tableRow }) { releaseChildren(of: parent) }
      guard children(of: parent).isEmpty else { return }
      let outer = self.parent(of: parent)
      remove(parent)
      tidy(outer)
    case .columns:
      guard inner.count < 2 else { return }
      let outer = self.parent(of: parent)
      if let last = inner.first, let position = position(of: parent) { move(self.type(of: last) == .column ? children(of: last) : [last], to: position) }
      remove(parent)
      tidy(outer)
    default: return
    }
  }
}
