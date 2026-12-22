import Foundation
import ShadowDesignSystem

#if canImport(UIKit)
  import UIKit
#else
  import AppKit
#endif

nonisolated extension NSAttributedString.Key {
  static let panelBox = NSAttributedString.Key("com.shadow.apps.reader.panel-box")
  static let panelEdge = NSAttributedString.Key("com.shadow.apps.reader.panel-edge")
  /// A page never ends with this paragraph: a panel's title or a table's header stays with what it introduces.
  static let keepsWithNext = NSAttributedString.Key("com.shadow.apps.reader.keeps-with-next")
  /// Padding that never opens a page.
  static let staysWithPrevious = NSAttributedString.Key("com.shadow.apps.reader.stays-with-previous")
}

nonisolated enum PanelEdge: Int {
  case top
  case bottom
}

/// One panel's background. Attributed text merges runs whose values are equal, so identity keeps two neighbouring panels apart.
nonisolated final class PanelBox: NSObject, @unchecked Sendable {
  let fill: ShadowRGBA
  let border: ShadowRGBA?
  let bar: ShadowRGBA?
  let inset: CGFloat
  let radius: CGFloat
  let isRightToLeft: Bool

  init(fill: ShadowRGBA, border: ShadowRGBA? = nil, bar: ShadowRGBA? = nil, inset: CGFloat, radius: CGFloat, isRightToLeft: Bool) {
    self.fill = fill
    self.border = border
    self.bar = bar
    self.inset = inset
    self.radius = radius
    self.isRightToLeft = isRightToLeft
  }

  func frame(minY: CGFloat, maxY: CGFloat, containerWidth: CGFloat) -> CGRect {
    CGRect(x: isRightToLeft ? 0 : inset, y: minY, width: max(0, containerWidth - inset), height: max(0, maxY - minY))
  }

  /// Draws the part of the box a page or a paragraph shows; a side without its edge runs on past the part, so it stays open.
  func draw(_ part: CGRect, hasTop: Bool, hasBottom: Bool, in context: CGContext) {
    guard part.width > 0, part.height > 0 else { return }
    var whole = part
    if !hasTop {
      whole.origin.y -= radius * 2
      whole.size.height += radius * 2
    }
    if !hasBottom { whole.size.height += radius * 2 }
    let corner = min(radius, whole.width / 2, whole.height / 2)
    context.saveGState()
    context.clip(to: part)
    context.addPath(CGPath(roundedRect: whole, cornerWidth: corner, cornerHeight: corner, transform: nil))
    context.setFillColor(PlatformColor(fill).cgColor)
    context.fillPath()
    if let bar {
      context.addPath(CGPath(roundedRect: whole, cornerWidth: corner, cornerHeight: corner, transform: nil))
      context.clip()
      context.setFillColor(PlatformColor(bar).cgColor)
      context.fill(CGRect(x: isRightToLeft ? whole.maxX - 3 : whole.minX, y: whole.minY, width: 3, height: whole.height))
    }
    if let border {
      let line = whole.insetBy(dx: 0.5, dy: 0.5)
      context.addPath(CGPath(roundedRect: line, cornerWidth: max(0, corner - 0.5), cornerHeight: max(0, corner - 0.5), transform: nil))
      context.setStrokeColor(PlatformColor(border).cgColor)
      context.setLineWidth(1)
      context.strokePath()
    }
    context.restoreGState()
  }

  static func edge(at offset: Int, in text: NSAttributedString) -> PanelEdge? {
    guard offset >= 0, offset < text.length else { return nil }
    return (text.attribute(.panelEdge, at: offset, effectiveRange: nil) as? Int).flatMap(PanelEdge.init(rawValue:))
  }
}

/// Draws panels behind a page, which `PageTextView` lays out with TextKit 1.
nonisolated final class PanelLayoutManager: NSLayoutManager {
  override func drawBackground(forGlyphRange glyphs: NSRange, at origin: CGPoint) {
    drawPanels(in: characterRange(forGlyphRange: glyphs, actualGlyphRange: nil), at: origin)
    super.drawBackground(forGlyphRange: glyphs, at: origin)
  }

  private func drawPanels(in range: NSRange, at origin: CGPoint) {
    guard let textStorage, range.length > 0, let context = Self.currentContext else { return }
    let whole = NSRange(location: 0, length: textStorage.length)
    var offset = range.location
    while offset < NSMaxRange(range) {
      var run = NSRange()
      let box = textStorage.attribute(.panelBox, at: offset, longestEffectiveRange: &run, in: whole) as? PanelBox
      if let box { draw(box, run: run, of: textStorage, at: origin, in: context) }
      offset = max(NSMaxRange(run), offset + 1)
    }
  }

  private func draw(_ box: PanelBox, run: NSRange, of text: NSAttributedString, at origin: CGPoint, in context: CGContext) {
    let glyphs = glyphRange(forCharacterRange: run, actualCharacterRange: nil)
    guard glyphs.length > 0, let container = textContainer(forGlyphAt: glyphs.location, effectiveRange: nil) else { return }
    var span: (minY: CGFloat, maxY: CGFloat)?
    enumerateLineFragments(forGlyphRange: glyphs) { line, _, lineContainer, _, _ in
      guard lineContainer === container else { return }
      span = (min(span?.minY ?? line.minY, line.minY), max(span?.maxY ?? line.maxY, line.maxY))
    }
    guard let span else { return }
    let shownEnd = NSMaxRange(characterRange(forGlyphRange: glyphRange(for: container), actualGlyphRange: nil))
    let part = box.frame(minY: span.minY, maxY: span.maxY, containerWidth: container.size.width).offsetBy(dx: origin.x, dy: origin.y)
    let hasBottom = NSMaxRange(run) <= shownEnd && PanelBox.edge(at: NSMaxRange(run) - 1, in: text) == .bottom
    box.draw(part, hasTop: PanelBox.edge(at: run.location, in: text) == .top, hasBottom: hasBottom, in: context)
  }

  private static var currentContext: CGContext? {
    #if canImport(UIKit)
      UIGraphicsGetCurrentContext()
    #else
      NSGraphicsContext.current?.cgContext
    #endif
  }
}

/// Draws panels behind a continuous chapter, which `ScrollTextView` lays out with TextKit 2, one paragraph at a time.
nonisolated final class PanelLayoutFragment: NSTextLayoutFragment {
  private struct Part {
    let box: PanelBox
    let frame: CGRect
    let edge: PanelEdge?
  }

  private var part: Part? {
    guard let text = (textElement as? NSTextParagraph)?.attributedString, text.length > 0, let box = text.attribute(.panelBox, at: 0, effectiveRange: nil) as? PanelBox,
      let width = textLayoutManager?.textContainer?.size.width
    else { return nil }
    let edge = PanelBox.edge(at: 0, in: text)
    // Paragraphs meet on fractional points, so each runs a point on under the next one and no page colour shows between them.
    let height = layoutFragmentFrame.height + (edge == .bottom ? 0 : 1)
    let frame = box.frame(minY: 0, maxY: height, containerWidth: width).offsetBy(dx: -layoutFragmentFrame.minX, dy: 0)
    return Part(box: box, frame: frame, edge: edge)
  }

  override var renderingSurfaceBounds: CGRect {
    guard let part else { return super.renderingSurfaceBounds }
    let origin = layoutFragmentFrame.origin
    let surface = super.renderingSurfaceBounds.union(part.frame.insetBy(dx: 0, dy: -1))
    return surface.offsetBy(dx: origin.x, dy: origin.y).integral.offsetBy(dx: -origin.x, dy: -origin.y)
  }

  override func draw(at point: CGPoint, in context: CGContext) {
    if let part {
      part.box.draw(part.frame.offsetBy(dx: point.x, dy: point.y), hasTop: part.edge == .top, hasBottom: part.edge == .bottom, in: context)
    }
    super.draw(at: point, in: context)
  }
}

nonisolated final class PanelLayoutDelegate: NSObject, NSTextLayoutManagerDelegate {
  func textLayoutManager(_ manager: NSTextLayoutManager, textLayoutFragmentFor location: any NSTextLocation, in element: NSTextElement) -> NSTextLayoutFragment {
    guard let text = (element as? NSTextParagraph)?.attributedString, text.length > 0, text.attribute(.panelBox, at: 0, effectiveRange: nil) != nil else {
      return NSTextLayoutFragment(textElement: element, range: element.elementRange)
    }
    return PanelLayoutFragment(textElement: element, range: element.elementRange)
  }
}
