import FolioCore

/// A row where it stands on screen. A row with several choices stands in the group of each.
nonisolated struct RowPlace: Hashable {
  var row: PageID
  var group: RowGroup.Key?
}

/// Cards as the arrow keys see them: lists beside each other, as the columns of a board or the lines of a gallery.
nonisolated struct CardMap: Equatable {
  let lists: [[RowPlace]]
  /// Whether the end of one list leads to the start of the next, as reading does.
  var wraps = false

  init(_ lists: [[RowPlace]], wraps: Bool = false) {
    self.lists = lists
    self.wraps = wraps
  }

  /// Cards in lines of so many, each group starting a line of its own.
  init(lines groups: [[RowPlace]], perLine: Int) {
    let count = max(perLine, 1)
    self.init(groups.flatMap { group in stride(from: 0, to: group.count, by: count).map { Array(group[$0..<min($0 + count, group.count)]) } }, wraps: true)
  }

  var first: RowPlace? { lists.lazy.compactMap(\.first).first }

  func position(of place: RowPlace) -> (list: Int, index: Int)? {
    for (list, places) in lists.enumerated() { if let index = places.firstIndex(of: place) { return (list, index) } }
    return nil
  }

  /// The card a step further along its own list; at an end nil, or the next list's nearest end where they follow each other.
  func along(_ place: RowPlace, by step: Int) -> RowPlace? {
    guard let (list, index) = position(of: place) else { return first }
    let next = index + step
    if lists[list].indices.contains(next) { return lists[list][next] }
    guard wraps, lists.indices.contains(list + step.signum()) else { return nil }
    return step > 0 ? lists[list + 1].first : lists[list - 1].last
  }

  /// The card at the same place in the next list that has any, or its last one when that is shorter.
  func across(_ place: RowPlace, by step: Int) -> RowPlace? {
    guard let (list, index) = position(of: place) else { return first }
    var next = list + step.signum()
    while lists.indices.contains(next) {
      if !lists[next].isEmpty { return lists[next][min(index, lists[next].count - 1)] }
      next += step.signum()
    }
    return nil
  }
}
