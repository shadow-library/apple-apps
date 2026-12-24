import CoreGraphics

/// How wide the columns of a table are on paper.
nonisolated enum PrintColumnWidths {
  /// `wishes` is the room each would like; `isOpen` marks those that take what is left over.
  static func fitting(_ wishes: [CGFloat], isOpen: [Bool], in width: CGFloat) -> [CGFloat] {
    let total = wishes.reduce(0, +)
    guard total > 0 else { return wishes.map { _ in width / CGFloat(max(wishes.count, 1)) } }
    guard total > width else {
      let open = zip(wishes, isOpen).reduce(0) { $0 + ($1.1 ? $1.0 : 0) }
      guard open > 0 else { return wishes }
      return zip(wishes, isOpen).map { wish, isOpen in isOpen ? wish + (width - total) * wish / open : wish }
    }
    // The widest give way first, so a narrow column keeps its words on one line.
    var limit = width
    var left = width
    var count = wishes.count
    for wish in wishes.sorted() {
      limit = left / CGFloat(count)
      guard wish < limit else { break }
      left -= wish
      count -= 1
    }
    return wishes.map { min($0, limit) }
  }

  /// How much smaller the words of a crowded table are set, never below what can be read.
  static func scale(_ wishes: [CGFloat], enough: CGFloat, in width: CGFloat) -> CGFloat {
    let needed = wishes.reduce(0) { $0 + min($1, enough) }
    return needed > width ? max(width / needed, 0.68) : 1
  }
}
