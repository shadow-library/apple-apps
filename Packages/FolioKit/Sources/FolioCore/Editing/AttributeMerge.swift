import ShadowCore

extension BlockAttributes {
  /// The current attributes with the members an edit changed, a table row's cells one by one, so that an edit of one never carries the others back to what they
  /// were. `allows` compares a changed member's value from before the edit with the one there now.
  static func merged(
    _ before: BlockAttributes, _ after: BlockAttributes, over current: BlockAttributes, _ allows: (JSONValue?, JSONValue?) -> Bool = { _, _ in true }
  ) -> BlockAttributes {
    guard before != after else { return current }
    var result = current
    for (name, change) in changes(from: before.members, to: after.members) {
      guard name == AttributeMember.cells else {
        if allows(change.before, current.members[name]) { result.members[name] = change.after }
        continue
      }
      var cells = current.members[name]?.objectValue ?? [:]
      for (column, change) in changes(from: change.before?.objectValue ?? [:], to: change.after?.objectValue ?? [:]) where allows(change.before, cells[column]) {
        cells[column] = change.after
      }
      result.members[name] = cells.isEmpty ? change.after?.objectValue.map { _ in .object([:]) } : .object(cells)
    }
    return result
  }

  /// The captions and cells that differ.
  static func changedPlaces(from before: BlockAttributes, to after: BlockAttributes) -> [AttributePlace] {
    guard before != after else { return [] }
    return before.places.filter { before.json(at: $0) != after.json(at: $0) } + after.places.filter { before.json(at: $0) == nil }
  }

  private static func changes(from before: [String: JSONValue], to after: [String: JSONValue]) -> [String: (before: JSONValue?, after: JSONValue?)] {
    var changes = [String: (before: JSONValue?, after: JSONValue?)]()
    for name in Set(before.keys).union(after.keys) where before[name] != after[name] { changes[name] = (before[name], after[name]) }
    return changes
  }
}
