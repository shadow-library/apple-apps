import CoreGraphics
import FolioCore

/// Every length the lines of a page are set with.
nonisolated enum BlockMeasure {
  /// One nested level, which is also the column of a bullet, a number, a box or a chevron.
  static let indent: CGFloat = 24
  static let gutter: CGFloat = 52
  static let barWidth: CGFloat = 3
  static let barInset: CGFloat = 16
  static let calloutPadding: CGFloat = 12
  static let calloutIcon: CGFloat = 28
  static let codePadding: CGFloat = 12
  static let bandGap: CGFloat = 4
  /// Between two columns: the strip that resizes them, then the handles of the blocks on the right.
  static let columnGap: CGFloat = 36
  /// Columns narrower than this stand below each other.
  static let narrowestColumn: CGFloat = 140

  struct Spacing: Hashable {
    let top: CGFloat
    let bottom: CGFloat
  }

  static func spacing(of block: Block?, isFirst: Bool) -> Spacing {
    guard let type = block?.type.known else { return Spacing(top: 4, bottom: 4) }
    switch type {
    case .heading1: return Spacing(top: isFirst ? 4 : 28, bottom: 4)
    case .heading2: return Spacing(top: isFirst ? 4 : 22, bottom: 3)
    case .heading3: return Spacing(top: isFirst ? 4 : 16, bottom: 2)
    case .bulleted, .numbered, .todo, .toggle, .pageLink: return Spacing(top: 2, bottom: 2)
    case .paragraph, .quote, .callout, .conditional: return Spacing(top: 4, bottom: 4)
    case .divider: return Spacing(top: 6, bottom: 6)
    case .code, .image, .file, .bookmark, .databaseView, .synced, .contents, .table, .tableRow, .columns, .column: return Spacing(top: 8, bottom: 8)
    }
  }

  static func bodySize(isSmall: Bool, isTouch: Bool) -> CGFloat { (isTouch ? 17 : 15) * (isSmall ? 0.88 : 1) }

  /// How high the first line of a block is, which is what a handle, a bullet and a box are centered on. Before Dynamic Type.
  static func firstLine(of block: Block?, isSmall: Bool, isTouch: Bool) -> CGFloat {
    let body = bodySize(isSmall: isSmall, isTouch: isTouch) * 1.22
    guard let type = block?.type.known else { return body }
    switch type {
    case .heading1: return body * 1.65
    case .heading2: return body * 1.32
    case .heading3: return body * 1.14
    case .divider: return 12
    case .code: return body * 0.88 + codePadding * 2
    case .image, .bookmark, .databaseView, .synced, .contents, .tableRow, .columns, .column: return 28
    // The Mac's header row is below the strip of the column menus.
    case .table: return isTouch ? 28 : 52
    case .file, .pageLink, .conditional: return 32
    case .paragraph, .bulleted, .numbered, .todo, .toggle, .quote, .callout: return body
    }
  }
}
