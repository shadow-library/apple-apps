import FolioCore

/// The rows a row stands among, which is where Move Up and Move Down move it.
nonisolated struct RowSiblings {
  let rows: [PageID]

  init(rows: [PageID]) {
    self.rows = rows
  }

  init(_ snapshot: DatabaseSnapshot, group: RowGroup.Key?) {
    rows = (group.flatMap { key in snapshot.groups.first { $0.key == key }?.rows } ?? snapshot.rows).map(\.id)
  }

  /// Before the row above the first of the moved ones; nil at the top.
  func up(_ moved: [PageID]) -> ListSpot<PageID>? {
    let moved = Set(moved)
    guard let first = rows.firstIndex(where: moved.contains), first > 0 else { return nil }
    return .before(rows[first - 1])
  }

  func down(_ moved: [PageID]) -> ListSpot<PageID>? {
    let moved = Set(moved)
    guard let last = rows.lastIndex(where: moved.contains), last < rows.count - 1 else { return nil }
    return .after(rows[last + 1])
  }
}
