import FolioCore

/// Which block a changed selection asks to see.
nonisolated enum CaretFollower {
  /// Nil when the caret stays in its block, and when so much was selected at once that no one block is what the owner looks at.
  static func block(from old: EditorSelection, to new: EditorSelection) -> BlockID? {
    let (before, after) = (old.blockIDs, new.blockIDs)
    guard let first = after.first, let last = after.last else { return nil }
    if first == last { return before == after ? nil : first }
    if last == before.last { return first == before.first ? nil : first }
    return first == before.first ? last : nil
  }

  /// How far down the line that shows a text a place in it is, from 0 to 1. A long text or a table may be higher than the screen, and showing that part of it at the
  /// same part of the screen always has the place in sight. Nil for a line that can simply be shown whole.
  static func depth(of place: TextPlace, at offset: Int, on line: BlockID, in tree: BlockTree) -> Double? {
    if line == place.block {
      guard let length = tree.text(at: place)?.length, length > longText else { return nil }
      return min(max(Double(offset) / Double(length), 0), 1)
    }
    let rows = tree.children(of: line)
    guard tree[line]?.type == .known(.table), let row = rows.firstIndex(of: place.block) else { return nil }
    return (Double(row) + 0.5) / Double(rows.count)
  }

  private static let longText = 400
}
