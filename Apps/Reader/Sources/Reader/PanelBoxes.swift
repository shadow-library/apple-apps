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

  fileprivate static var currentContext: CGContext? {
    #if canImport(UIKit)
      UIGraphicsGetCurrentContext()
    #else
      NSGraphicsContext.current?.cgContext
    #endif
  }
}

/// The stretch of one panel that a continuous chapter has laid out around the visible text, in the text container's coordinates.
nonisolated struct PanelStretch: Equatable {
  let box: PanelBox
  var frame: CGRect
  let hasTop: Bool
  var hasBottom: Bool

  static func laidOut(in manager: NSTextLayoutManager) -> [PanelStretch] {
    guard let visible = manager.textViewportLayoutController.viewportRange, let width = manager.textContainer?.size.width else { return [] }
    var stretches = [PanelStretch]()
    manager.enumerateTextLayoutFragments(from: visible.location, options: []) { fragment in
      guard fragment.rangeInElement.location.compare(visible.endLocation) == .orderedAscending else { return false }
      guard let text = (fragment.textElement as? NSTextParagraph)?.attributedString, text.length > 0,
        let box = text.attribute(.panelBox, at: 0, effectiveRange: nil) as? PanelBox
      else { return true }
      let edge = PanelBox.edge(at: 0, in: text)
      let lines = fragment.layoutFragmentFrame
      if let last = stretches.last, last.box === box {
        stretches[stretches.count - 1].frame.size.height = lines.maxY - last.frame.minY
        stretches[stretches.count - 1].hasBottom = edge == .bottom
      } else {
        let frame = box.frame(minY: lines.minY, maxY: lines.maxY, containerWidth: width)
        stretches.append(PanelStretch(box: box, frame: frame, hasTop: edge == .top, hasBottom: edge == .bottom))
      }
      return true
    }
    return stretches
  }
}

/// Draws panels behind a continuous chapter, which `ScrollTextView` lays out with TextKit 2. TextKit draws one paragraph at a time and rounds where each
/// one goes, so a panel drawn by its paragraphs shows seams between them.
final class PanelBackdrop {
  private var stretches = [PanelStretch]()
  private var views = [PanelView]()

  func update(in view: PlatformView, manager: NSTextLayoutManager, origin: CGPoint) {
    let stretches = PanelStretch.laidOut(in: manager)
      .map { stretch in
        var placed = stretch
        let frame = stretch.frame.offsetBy(dx: origin.x, dy: origin.y)
        placed.frame = CGRect(x: frame.minX, y: frame.minY.rounded(), width: frame.width, height: frame.maxY.rounded() - frame.minY.rounded())
        return placed
      }
    guard stretches != self.stretches else { return }
    self.stretches = stretches
    while views.count > stretches.count { views.removeLast().removeFromSuperview() }
    while views.count < stretches.count { views.append(PanelView()) }
    for (panel, stretch) in zip(views, stretches) {
      panel.show(stretch)
      if panel.superview !== view { view.insertBehindText(panel) }
    }
  }
}

private final class PanelView: PlatformView {
  private var stretch: PanelStretch?

  func show(_ stretch: PanelStretch) {
    guard stretch != self.stretch else { return }
    self.stretch = stretch
    frame = stretch.frame
    #if canImport(UIKit)
      isOpaque = false
      isUserInteractionEnabled = false
      contentMode = .redraw
      setNeedsDisplay()
    #else
      needsDisplay = true
    #endif
  }

  override func draw(_ rect: CGRect) {
    guard let stretch, let context = PanelLayoutManager.currentContext else { return }
    stretch.box.draw(bounds, hasTop: stretch.hasTop, hasBottom: stretch.hasBottom, in: context)
  }

  #if canImport(AppKit)
    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
  #endif
}

extension PlatformView {
  fileprivate func insertBehindText(_ view: PlatformView) {
    #if canImport(UIKit)
      insertSubview(view, at: 0)
    #else
      addSubview(view, positioned: .below, relativeTo: nil)
    #endif
  }
}
