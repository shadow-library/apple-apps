import CoreGraphics
import FolioCore

/// How wide the columns of a table are drawn: as the owner set them, the others an equal part of what is left, and wider than the page when that leaves too little.
nonisolated enum TableWidths {
  static let narrowest: CGFloat = 40
  static let comfortable: CGFloat = 120

  static func widths(of columns: [TableColumn], in available: CGFloat) -> [CGFloat] {
    let open = columns.count { $0.width == nil }
    let taken = columns.reduce(CGFloat(0)) { $0 + CGFloat($1.width ?? 0) }
    let share = open == 0 ? 0 : max(((available - taken) / CGFloat(open)).rounded(.down), comfortable)
    return columns.map { $0.width.map { max(CGFloat($0), narrowest) } ?? share }
  }

  /// The leading edge of each column, and the end of the last.
  static func edges(_ widths: [CGFloat]) -> [CGFloat] { widths.reduce(into: [0]) { $0.append(($0.last ?? 0) + $1) } }

  static func column(at x: CGFloat, _ widths: [CGFloat]) -> Int? {
    let edges = edges(widths)
    return widths.indices.first { x >= edges[$0] && x < edges[$0 + 1] }
  }

  static func resized(_ width: CGFloat, by delta: CGFloat) -> Int { Int(min(max(width + delta, narrowest), 2000).rounded()) }
}
