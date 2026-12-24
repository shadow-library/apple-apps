/// What an edit changed: each touched block before and after. Applying one changes a field only where it still has its value from before, so undoing an edit never
/// takes back what another device wrote since.
public struct BlockPatch: Hashable, Sendable {
  public struct Entry: Hashable, Sendable {
    public var before: PlacedBlock?
    public var after: PlacedBlock?

    public init(before: PlacedBlock?, after: PlacedBlock?) {
      self.before = before
      self.after = after
    }
  }

  public private(set) var entries: [BlockID: Entry]

  public init(_ entries: [BlockID: Entry] = [:]) {
    self.entries = entries.filter { $0.value.before != $0.value.after }
  }

  public init(from before: BlockTree, to after: BlockTree) {
    var entries = [BlockID: Entry]()
    for (id, old) in before.placed where after.placed[id] != old { entries[id] = Entry(before: old, after: after.placed[id]) }
    for (id, new) in after.placed where before.placed[id] == nil { entries[id] = Entry(before: nil, after: new) }
    self.entries = entries
  }

  public var isEmpty: Bool { entries.isEmpty }
  public var inverse: BlockPatch { BlockPatch(entries.mapValues { Entry(before: $0.after, after: $0.before) }) }

  /// This edit and then another as one, as typing is undone a stretch at a time.
  public func followed(by next: BlockPatch) -> BlockPatch {
    var merged = entries
    for (id, entry) in next.entries { merged[id] = Entry(before: merged[id].map(\.before) ?? entry.before, after: entry.after) }
    return BlockPatch(merged)
  }
}

extension BlockTree {
  /// Changes each field the patch changed, but only where it still has its value from before.
  public func applying(_ patch: BlockPatch) -> BlockTree {
    var changed = [BlockID: PlacedBlock?]()
    for (id, entry) in patch.entries {
      switch (entry.before, entry.after, placed[id]) {
      case (nil, let after?, nil): changed[id] = .some(after)
      case (let before?, nil, let current?) where before.block == current.block: changed[id] = .some(nil)
      case (let before?, let after?, let current?): changed[id] = Self.merged(before, after, over: current) { $0 == $1 }
      default: continue
      }
    }
    var tree = self
    tree.replace(changed)
    return tree
  }

  /// This tree, which was edited from `base`, on top of a newer one: what was edited here stays and everything else follows `stored`. A block edited here and
  /// removed elsewhere comes back, since losing words is worse than keeping a block.
  public func rebased(from base: BlockTree, onto stored: BlockTree) -> BlockTree {
    var changed = [BlockID: PlacedBlock?]()
    var versions = stored.versions
    var attributeVersions = stored.attributeVersions
    let seen = { (id: BlockID) in self.attributeVersions[id] ?? base.attributeVersions[id] ?? AttributeVersions() }
    for (id, entry) in BlockPatch(from: base, to: self).entries {
      guard let after = entry.after else {
        changed[id] = .some(nil)
        if let version = self.versions[id] { versions[id] = version }
        attributeVersions[id] = seen(id)
        continue
      }
      guard let before = entry.before, let current = stored.placed[id] else {
        // Written as a whole, over whatever texts it was removed with.
        changed[id] = .some(after)
        if let version = self.versions[id] ?? base.versions[id] { versions[id] = version }
        if let version = self.attributeVersions[id] { attributeVersions[id] = version } else if entry.before != nil { attributeVersions[id] = seen(id) }
        continue
      }
      changed[id] = Self.merged(before, after, over: current) { _, _ in true }
      if before.block.text != after.block.text { versions[id] = self.versions[id] }
      let edited = BlockAttributes.changedPlaces(from: before.block.attributes, to: after.block.attributes)
      guard !edited.isEmpty else { continue }
      // Kept even when it is empty, which says that nothing newer was seen.
      attributeVersions[id, default: AttributeVersions()].merge(seen(id), at: edited)
    }
    var tree = stored
    tree.replace(changed)
    tree.setVersions(versions, attributeVersions)
    return tree
  }

  /// `allows` compares a changed field's value from before with the one there now.
  private static func merged(_ before: PlacedBlock, _ after: PlacedBlock, over current: PlacedBlock, _ allows: (AnyHashable, AnyHashable) -> Bool) -> PlacedBlock {
    func pick<Value: Hashable>(_ path: KeyPath<PlacedBlock, Value>) -> Value {
      let (old, new, now) = (before[keyPath: path], after[keyPath: path], current[keyPath: path])
      return old != new && allows(old, now) ? new : now
    }
    var result = current
    if before.parent != after.parent || before.rank != after.rank, allows(before.parent, current.parent), allows(before.rank, current.rank) {
      result.parent = after.parent
      result.rank = after.rank
    }
    result.block.type = pick(\.block.type)
    result.block.text = pick(\.block.text)
    result.block.attributes = .merged(before.block.attributes, after.block.attributes, over: current.block.attributes) { allows($0, $1) }
    result.block.isChecked = pick(\.block.isChecked)
    return result
  }
}
