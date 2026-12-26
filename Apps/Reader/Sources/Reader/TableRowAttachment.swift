import Foundation
import ShadowDesignSystem
import ShadowReading
import Synchronization

#if canImport(UIKit)
  import UIKit
#else
  import AppKit
#endif

/// The columns a table's rows share. A table too wide for the page is laid out wider and drawn smaller, down to `minimumScale`; past that its cells would break
/// inside words, so each row is stacked instead, a line for every cell under its header's name.
nonisolated final class TableColumns: @unchecked Sendable {
  struct Layout {
    let widths: [CGFloat]
    let scale: CGFloat
    var isStacked = false
  }

  static let minimumScale: CGFloat = 0.75
  private static let measuredRows = 200

  let padding: CGSize
  private let natural: [CGFloat]
  private let minimum: [CGFloat]
  private let fillsWidth: Bool
  private let compactWidth: CGFloat
  private let layouts = Mutex<[CGFloat: Layout]>([:])

  init(rows: [[NSAttributedString]], count: Int, padding: CGSize, fillsWidth: Bool, compactWidth: CGFloat) {
    self.padding = padding
    self.fillsWidth = fillsWidth
    self.compactWidth = compactWidth
    var natural = [CGFloat](repeating: 0, count: count)
    var minimum = [CGFloat](repeating: 0, count: count)
    for row in rows.prefix(Self.measuredRows) {
      for (column, cell) in row.enumerated() {
        natural[column] = max(natural[column], cell.size().width)
        minimum[column] = max(minimum[column], Self.longestWord(in: cell))
      }
    }
    self.natural = natural.map { ($0 + padding.width * 2).rounded(.up) + 1 }
    self.minimum = minimum.map { ($0 + padding.width * 2).rounded(.up) + 1 }
  }

  func layout(width: CGFloat) -> Layout {
    if let known = layouts.withLock({ $0[width] }) { return known }
    let layout = resolve(width)
    layouts.withLock { $0[width] = layout }
    return layout
  }

  private func resolve(_ available: CGFloat) -> Layout {
    let naturalTotal = natural.reduce(0, +)
    let minimumTotal = minimum.reduce(0, +)
    guard available > 0, naturalTotal > 0 else { return Layout(widths: natural.map { _ in 0 }, scale: 1) }
    if naturalTotal <= available {
      let target = fillsWidth ? available : min(available, max(naturalTotal, compactWidth))
      return Layout(widths: natural.map { $0 * target / naturalTotal }, scale: 1)
    }
    if minimumTotal <= available {
      let slack = (available - minimumTotal) / max(naturalTotal - minimumTotal, 1)
      return Layout(widths: zip(natural, minimum).map { $1 + ($0 - $1) * slack }, scale: 1)
    }
    let scale = available / minimumTotal
    return scale < Self.minimumScale ? Layout(widths: [available], scale: 1, isStacked: true) : Layout(widths: minimum, scale: scale)
  }

  private static func longestWord(in cell: NSAttributedString) -> CGFloat {
    let text = cell.string as NSString
    var longest = CGFloat(0)
    var start = 0
    while start < text.length {
      let space = text.rangeOfCharacter(from: .whitespacesAndNewlines, range: NSRange(location: start, length: text.length - start))
      let end = space.location == NSNotFound ? text.length : space.location
      if end > start { longest = max(longest, cell.attributedSubstring(from: NSRange(location: start, length: end - start)).size().width) }
      start = space.location == NSNotFound ? text.length : NSMaxRange(space)
    }
    return longest
  }
}

/// One table row, drawn as a picture on its own line: neither text system on iOS lays out tables.
nonisolated final class TableRowAttachment: NSTextAttachment {
  let label: String
  private let cells: [NSAttributedString]
  private let stacked: NSAttributedString?
  private let columns: TableColumns
  private let rule: ShadowRGBA?
  private let ruleWidth: CGFloat
  private let insets: (leading: CGFloat, trailing: CGFloat)
  private let isRightToLeft: Bool

  /// `stacked` is the whole row as lines of text, or nil for a header, whose names its rows then carry.
  init(
    cells: [NSAttributedString], stacked: NSAttributedString?, columns: TableColumns, rule: ShadowRGBA?, ruleWidth: CGFloat,
    insets: (leading: CGFloat, trailing: CGFloat), isRightToLeft: Bool, label: String
  ) {
    self.cells = cells
    self.stacked = stacked
    self.columns = columns
    self.rule = rule
    self.ruleWidth = ruleWidth
    self.insets = insets
    self.isRightToLeft = isRightToLeft
    self.label = label
    super.init(data: nil, ofType: nil)
    let marker = PlatformImage()
    #if os(macOS)
      marker.accessibilityDescription = label
    #endif
    image = marker
  }

  required init?(coder: NSCoder) {
    return nil
  }

  var stackedText: String? { stacked?.string }

  func isStacked(in container: CGSize) -> Bool {
    columns.layout(width: width(in: container)).isStacked
  }

  private func width(in container: CGSize) -> CGFloat {
    max(0, container.width - insets.leading - insets.trailing - 0.5)
  }

  func fitted(in container: CGSize?) -> CGRect {
    guard let container else { return .zero }
    let width = width(in: container)
    guard width > 1, width < 100_000 else { return .zero }
    let layout = columns.layout(width: width)
    let natural = (height(for: layout) * layout.scale).rounded(.up)
    let isPage = container.height > 0 && container.height < 100_000
    return CGRect(x: 0, y: 0, width: width, height: isPage ? min(natural, (container.height * FittedImageAttachment.pageShare).rounded(.down)) : natural)
  }

  private func height(for layout: TableColumns.Layout) -> CGFloat {
    let tallest = zip(shown(in: layout), layout.widths).map { cell, width in Self.size(of: cell, width: width - columns.padding.width * 2).height }.max() ?? 0
    return tallest + columns.padding.height * 2
  }

  private func shown(in layout: TableColumns.Layout) -> [NSAttributedString] {
    layout.isStacked ? [stacked ?? NSAttributedString()] : cells
  }

  private static let options: TextDrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]

  private static func size(of cell: NSAttributedString, width: CGFloat) -> CGSize {
    guard cell.length > 0 else { return .zero }
    return cell.boundingRect(with: CGSize(width: max(1, width), height: .greatestFiniteMagnitude), options: options, context: nil).size
  }

  private func draw(in bounds: CGRect, context: CGContext) {
    let layout = columns.layout(width: bounds.width)
    let height = height(for: layout)
    guard height > 0 else { return }
    let scale = min(layout.scale, bounds.height / height)
    let tableWidth = layout.widths.reduce(0, +)
    context.saveGState()
    context.scaleBy(x: scale, y: scale)
    let total = bounds.width / scale
    var x = isRightToLeft ? total : 0
    for (cell, width) in zip(shown(in: layout), layout.widths) {
      if isRightToLeft { x -= width }
      let frame = CGRect(x: x, y: 0, width: width, height: height).insetBy(dx: columns.padding.width, dy: columns.padding.height)
      cell.draw(with: frame, options: Self.options, context: nil)
      if !isRightToLeft { x += width }
    }
    if let rule {
      let thickness = ruleWidth / scale
      context.setFillColor(PlatformColor(rule).cgColor)
      context.fill(CGRect(x: isRightToLeft ? total - tableWidth : 0, y: height - thickness, width: tableWidth, height: thickness))
    }
    context.restoreGState()
  }

  func picture(size: CGSize) -> PlatformImage? {
    guard size.width > 0, size.height > 0 else { return nil }
    let bounds = CGRect(origin: .zero, size: size)
    #if canImport(UIKit)
      let picture = UIGraphicsImageRenderer(size: size).image { self.draw(in: bounds, context: $0.cgContext) }
      return picture
    #else
      let picture = NSImage(size: size, flipped: true) { _ in
        guard let context = NSGraphicsContext.current?.cgContext else { return false }
        self.draw(in: bounds, context: context)
        return true
      }
      picture.accessibilityDescription = label
      return picture
    #endif
  }

  override func attachmentBounds(for container: NSTextContainer?, proposedLineFragment: CGRect, glyphPosition: CGPoint, characterIndex: Int) -> CGRect {
    fitted(in: container?.size)
  }

  override func attachmentBounds(
    for attributes: [NSAttributedString.Key: Any], location: any NSTextLocation, textContainer: NSTextContainer?, proposedLineFragment: CGRect, position: CGPoint
  ) -> CGRect {
    fitted(in: textContainer?.size)
  }

  override func image(forBounds imageBounds: CGRect, textContainer: NSTextContainer?, characterIndex: Int) -> PlatformImage? {
    picture(size: imageBounds.size)
  }

  override func image(for bounds: CGRect, attributes: [NSAttributedString.Key: Any], location: any NSTextLocation, textContainer: NSTextContainer?) -> PlatformImage? {
    picture(size: bounds.size)
  }
}
