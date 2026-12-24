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
}
