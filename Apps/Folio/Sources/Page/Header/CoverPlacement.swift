import CoreGraphics
import FolioCore

/// How a cover's picture lies in the band that shows a part of it. The place is how far down the hidden part starts, in thousandths, as `PageCover` keeps it.
nonisolated struct CoverPlacement: Equatable {
  static let first = 0
  static let middle = 500
  static let last = 1000
  static let step = 100

  /// The picture's size when it fills the band.
  let size: CGSize
  let band: CGSize

  init(width: Int?, height: Int?, in band: CGSize) {
    self.band = band
    guard let width, let height, width > 0, height > 0, band.width > 0, band.height > 0 else {
      size = band
      return
    }
    let scale = max(band.width / CGFloat(width), band.height / CGFloat(height))
    size = CGSize(width: CGFloat(width) * scale, height: CGFloat(height) * scale)
  }

  /// How much of the picture is above or below the band.
  var hidden: CGFloat { max(size.height - band.height, 0) }
  var canMove: Bool { hidden >= 1 }

  /// Where the picture's top edge goes, from the top of the band.
  func top(at place: Int) -> CGFloat { -hidden * CGFloat(Self.fitted(place)) / 1000 }

  /// The place after the picture was dragged down by some points; dragging down shows more of its top.
  func place(_ start: Int, draggedBy distance: CGFloat) -> Int {
    guard canMove else { return start }
    return Self.fitted(start - Int((distance / hidden * 1000).rounded()))
  }

  static func fitted(_ place: Int) -> Int { min(max(place, first), last) }
}
