import CoreGraphics
import FolioCore

/// The columns of a table beside each other, in points on screen from the leading edge. The first one stays in sight while the others pass under it.
nonisolated struct GridColumns: Equatable {
  struct Column: Identifiable, Equatable {
    let field: DatabaseField
    let index: Int
    let start: CGFloat
    let width: CGFloat

    var id: FieldKey { field.key }
    var end: CGFloat { start + width }
  }

  let columns: [Column]
  /// Room before the first column for the handles of the rows.
  let gutter: CGFloat
  /// Room after the last one, where a column can be added.
  let trailing: CGFloat

  /// `widths` stand in for those of the view while a column is being resized. The first column never takes more than its share of a narrow window.
  init(_ fields: [DatabaseField], widths: [FieldKey: Int] = [:], scale: CGFloat = 1, viewport: CGFloat, share: CGFloat = 0.6, gutter: CGFloat = 0, trailing: CGFloat = 0) {
    var start = gutter
    columns = fields.enumerated().map { index, field in
      let wanted = CGFloat(widths[field.key] ?? field.width) * scale
      let width = (index == 0 ? min(wanted, max(viewport * share - gutter, Self.leastPinned)) : wanted).rounded()
      defer { start += width }
      return Column(field: field, index: index, start: start, width: width)
    }
    self.gutter = gutter
    self.trailing = trailing
  }

  static let leastPinned: CGFloat = 96

  var width: CGFloat { (columns.last?.end ?? gutter) + trailing }
  /// What stays at the leading edge: the handles and the first column.
  var pinned: CGFloat { columns.first?.end ?? gutter }

  subscript(field: FieldKey) -> Column? { columns.first { $0.id == field } }

  /// The columns beside the first one that show when it is scrolled so far, with one more on either side so that they are there before they show.
  func window(offset: CGFloat, viewport: CGFloat) -> Range<Int> {
    guard columns.count > 1 else { return 1..<1 }
    let first = columns.dropFirst().firstIndex { $0.end > offset + pinned } ?? columns.count
    let last = columns.dropFirst().lastIndex { $0.start < offset + viewport } ?? 0
    let lower = max(first - 1, 1)
    return lower..<max(min(last + 2, columns.count), lower)
  }

  /// The empty stretch between the first column and the first one that is drawn.
  func lead(before window: Range<Int>) -> CGFloat { columns.indices.contains(window.lowerBound) ? columns[window.lowerBound].start - pinned : 0 }

  /// The column at a distance from the leading edge of the content. The first one covers what is scrolled under it.
  func index(at x: CGFloat, offset: CGFloat) -> Int? {
    guard let last = columns.last else { return nil }
    if x < offset + pinned { return 0 }
    return x >= last.end ? last.index : columns.firstIndex { x < $0.end }
  }

  /// The place a column dropped here goes to, from 0 before the first to the count after the last.
  func insertion(at x: CGFloat, offset: CGFloat) -> Int {
    guard let index = index(at: x, offset: offset) else { return 0 }
    let column = columns[index]
    let start = index == 0 ? column.start + offset : column.start
    return x < start + column.width / 2 ? index : index + 1
  }

  /// Where the line that marks a place stands.
  func position(of insertion: Int, offset: CGFloat) -> CGFloat {
    if insertion == 0 { return gutter + offset }
    guard insertion < columns.count else { return columns.last?.end ?? gutter }
    // What is pinned hides the columns under it, and the line must not vanish with them.
    return max(columns[insertion].start, offset + pinned)
  }

  /// The spot that puts a column at a place; nil when that is where it is.
  func spot(for field: FieldKey, at insertion: Int) -> ListSpot<FieldKey>? {
    guard let current = columns.firstIndex(where: { $0.id == field }), insertion != current, insertion != current + 1 else { return nil }
    return insertion < columns.count ? .before(columns[insertion].id) : columns.last.map { .after($0.id) }
  }

  /// The width a column gets when its edge is dragged, as the view stores it, for the standard text size.
  static func width(_ field: DatabaseField, draggedTo width: CGFloat, scale: CGFloat) -> Int {
    min(max(Int((width / scale).rounded()), ViewDefaults.widths.lowerBound), ViewDefaults.widths.upperBound)
  }
}
