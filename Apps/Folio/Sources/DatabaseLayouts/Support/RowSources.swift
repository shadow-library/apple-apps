import FolioCore

/// The groups that rows moved together leave, since a selection can reach over several.
nonisolated enum RowSources {
  /// For each row the group that the one under the pointer was taken from, when it is in that too. Else the target, where it is already, or the first that has it.
  static func groups(of rows: [PageID], takenFrom source: RowGroup.Key?, to target: RowGroup.Key, in groups: [RowGroup]) -> [PageID: RowGroup.Key] {
    let wanted = Set(rows)
    var found = [PageID: RowGroup.Key]()
    for group in groups.filter({ $0.key == source }) + groups.filter({ $0.key == target }) + groups {
      for row in group.rows where wanted.contains(row.id) && found[row.id] == nil { found[row.id] = group.key }
    }
    return found
  }
}
