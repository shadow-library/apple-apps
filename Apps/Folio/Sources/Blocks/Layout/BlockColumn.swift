import CoreGraphics

/// The column the blocks of a page stand in, in line with `PageFrame`, which places the header. The handles hang in its margin, so words start at the same place whether or not one shows.
nonisolated struct BlockColumn: Hashable {
  static let readableWidth: CGFloat = 720

  let margin: CGFloat
  let trailing: CGFloat
  /// The room beside the words for the handle and, where there is a pointer, the insert button.
  let gutter: CGFloat
  /// Of the words with what is nested in them; infinite when the owner wants the whole width.
  let maxWidth: CGFloat

  init(isCompact: Bool, isFullWidth: Bool) {
    margin = isCompact ? 28 : 64
    trailing = isCompact ? 20 : 48
    gutter = isCompact ? 28 : BlockMeasure.gutter
    maxWidth = isFullWidth ? .infinity : Self.readableWidth
  }

  private init(nestedIn gutter: CGFloat) {
    margin = gutter
    trailing = 0
    self.gutter = gutter
    maxWidth = .infinity
  }

  /// Inside a column of blocks the space between two columns holds the handle.
  static let nested = BlockColumn(nestedIn: 24)
}

extension BlockColumn {
  /// From where to where the words of an unnested block go in a line as wide as the page.
  func span(in width: CGFloat) -> ClosedRange<CGFloat> {
    let free = max(width - margin - trailing, 1)
    let words = min(free, maxWidth)
    let start = margin + (free - words) / 2
    return start...(start + words)
  }
}
