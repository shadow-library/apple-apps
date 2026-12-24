import CoreGraphics
import FolioCore

/// How wide the columns of a board are, and which of them give up their width.
nonisolated struct BoardFit: Equatable {
  let width: CGFloat
  let spacing: CGFloat
  let strip: CGFloat
  /// Empty columns that are drawn as a narrow strip because not all columns fit beside each other.
  let collapsed: Set<RowGroup.Key>

  static let strip: CGFloat = 44

  /// On a narrow window one column shows with the start of the next. `opened` are those the owner wants to see whole although they are empty.
  init(_ columns: [RowGroup], size: CardSize, viewport: CGFloat, isNarrow: Bool, scale: CGFloat = 1, spacing: CGFloat = 12, opened: Set<RowGroup.Key> = []) {
    let wanted = Self.width(of: size) * scale
    width = isNarrow ? max(viewport - 56, 200) : min(wanted, max(viewport - 56, 200))
    self.spacing = spacing
    strip = Self.strip
    let all = CGFloat(columns.count) * (width + spacing) + spacing
    let empty = columns.filter { $0.rows.isEmpty && !opened.contains($0.key) }
    // A board without any cards would be nothing but strips.
    collapsed = all > viewport && empty.count < columns.count ? Set(empty.map(\.key)) : []
  }

  func width(of key: RowGroup.Key) -> CGFloat { collapsed.contains(key) ? strip : width }

  static func width(of size: CardSize) -> CGFloat {
    switch size {
    case .small: 240
    case .medium: 280
    case .large: 340
    }
  }
}

/// Where cards that are being dragged would go in a column.
nonisolated struct BoardInsertion: Equatable {
  let group: RowGroup.Key
  /// Nil when the cards only join the column, whose order the view makes.
  var spot: ListSpot<PageID>?
  /// Where the line that marks the spot stands in the column's content.
  var line: CGFloat?

  /// `frames` are the loaded cards of the column from top to bottom.
  init(_ group: RowGroup.Key, at y: CGFloat, in frames: [(id: PageID, frame: CGRect)], arranges: Bool, spacing: CGFloat) {
    self.group = group
    guard arranges else { return }
    guard let (index, isLowerHalf) = FrameSearch.item(at: y, in: frames) else {
      spot = .last
      line = 0
      return
    }
    let (id, frame) = frames[index]
    spot = isLowerHalf ? .after(id) : .before(id)
    line = isLowerHalf ? frame.maxY + spacing / 2 : frame.minY - spacing / 2
  }
}

/// Where a column of a board that is being dragged would go. Only columns of choices have an order to change.
nonisolated enum BoardOrder {
  /// `frames` are the loaded columns, `x` and the line that marks the spot count from the left as they do. Nil where the column would stay in its place.
  static func spot(for moved: OptionID, at x: CGFloat, in frames: [RowGroup.Key: CGRect], isReversed: Bool = false) -> (spot: ListSpot<OptionID>, line: CGFloat)? {
    let options = frames.compactMap { entry -> (id: OptionID, frame: CGRect)? in if case .option(let id) = entry.key { (id, entry.value) } else { nil } }
      .sorted { $0.frame.minX < $1.frame.minX }
    guard let to = options.indices.min(by: { distance(options[$0].frame, x) < distance(options[$1].frame, x) }), options[to].id != moved else { return nil }
    let nearest = options[to]
    let isRight = x > nearest.frame.midX
    if let from = options.firstIndex(where: { $0.id == moved }), isRight ? to + 1 == from : to - 1 == from { return nil }
    return (isRight != isReversed ? .after(nearest.id) : .before(nearest.id), isRight ? nearest.frame.maxX : nearest.frame.minX)
  }

  static func distance(_ frame: CGRect, _ x: CGFloat) -> CGFloat { x < frame.minX ? frame.minX - x : max(x - frame.maxX, 0) }
}
