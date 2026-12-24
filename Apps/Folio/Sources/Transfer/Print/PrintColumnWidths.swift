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

  private static let smallestScale: CGFloat = 0.68

  /// Which columns stand beside one another. A table with more of them than can be read on the sheet goes on below itself, where its first column comes again to say
  /// which row is which.
  static func bands(_ wishes: [CGFloat], enough: CGFloat, in width: CGFloat) -> [[Int]] {
    let needs = wishes.map { min($0, enough) * smallestScale }
    guard needs.count > 2, needs.reduce(0, +) > width else { return [Array(wishes.indices)] }
    var bands: [[Int]] = []
    var band = [0]
    var left = width - needs[0]
    for index in needs.indices.dropFirst() {
      if needs[index] > left, band.count > 1 {
        bands.append(band)
        band = [0]
        left = width - needs[0]
      }
      band.append(index)
      left -= needs[index]
    }
    return bands + [band]
  }

  /// How much smaller the words of a crowded table are set, never below what can be read.
  static func scale(_ wishes: [CGFloat], enough: CGFloat, in width: CGFloat) -> CGFloat {
    let needed = wishes.reduce(0) { $0 + min($1, enough) }
    return needed > width ? max(width / needed, smallestScale) : 1
  }
}
