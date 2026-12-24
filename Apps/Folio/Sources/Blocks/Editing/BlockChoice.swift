import FolioCore

nonisolated enum BlockChoice {
  /// A block taken into the chosen ones or out of them. What is nested in a chosen block is chosen with it.
  static func toggled(_ id: BlockID, in chosen: [BlockID], _ tree: BlockTree) -> [BlockID] {
    if chosen.contains(id) { return chosen.filter { $0 != id } }
    if let holder = chosen.first(where: { tree.isInside(id, $0) }) { return chosen.filter { $0 != holder } }
    return chosen.filter { !tree.isInside($0, id) } + [id]
  }
}
