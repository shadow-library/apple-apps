import CoreGraphics
import FolioCore

/// Where cards that are being dragged over a gallery would go.
nonisolated struct GalleryInsertion: Equatable {
  let group: RowGroup.Key?
  var spot: ListSpot<PageID>?
  /// The line beside a card that marks the spot, in the space of the content.
  var line: CGRect?

  init(group: RowGroup.Key?) {
    self.group = group
  }

  /// Beside the nearest card: before it on its leading half and after it on the other. Nil where there are no cards.
  init?(at point: CGPoint, in frames: [RowPlace: CGRect], arranges: Bool, isReversed: Bool, spacing: CGFloat) {
    guard let (place, frame) = frames.min(by: { Self.distance($0.value, point) < Self.distance($1.value, point) }) else { return nil }
    group = place.group
    guard arranges else { return }
    let isRight = point.x > frame.midX
    spot = isRight != isReversed ? .after(place.row) : .before(place.row)
    line = CGRect(x: (isRight ? frame.maxX + spacing / 2 : frame.minX - spacing / 2) - 1, y: frame.minY, width: 2, height: frame.height)
  }

  /// Lines count more than columns, so that a point beside the last card of a line still means that line.
  private static func distance(_ frame: CGRect, _ point: CGPoint) -> CGFloat {
    let across = max(frame.minX - point.x, point.x - frame.maxX, 0)
    let down = max(frame.minY - point.y, point.y - frame.maxY, 0)
    return across + down * 8
  }
}

/// How many cards of a size stand on a line, as an adaptive grid counts them.
nonisolated enum GalleryLines {
  static func count(width: CGFloat, least: CGFloat, spacing: CGFloat) -> Int { max(Int((width + spacing) / (least + spacing)), 1) }
}
