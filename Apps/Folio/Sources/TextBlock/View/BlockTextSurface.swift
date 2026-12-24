import CoreGraphics
import Foundation

/// The keys a text view asks about before it answers them itself.
nonisolated enum TextKey: Hashable {
  case enter, softReturn, tab, backtab, escape, up, down, left, right, backspace, deleteForward, selectAll
}

/// The text view of a block, as its controller sees it. Offsets count what the view holds, where a mention is one character; rectangles are in the view's own space,
/// which runs down.
@MainActor
protocol BlockTextSurface: AnyObject {
  var content: NSAttributedString { get }
  var selectedUnits: Range<Int> { get }
  /// The system is working on characters that are not text yet: an input method composes, or Writing Tools rewrite.
  var isComposing: Bool { get }
  var isInWindow: Bool { get }
  var hasKeyboard: Bool { get }
  /// Nothing else on the page is being typed into.
  var isKeyboardFree: Bool { get }
  /// The owner is dragging a selection.
  var isTracking: Bool { get }
  /// The last thing that touched the text was a pointer, so that small bars beside it can be reached.
  var usesPointer: Bool { get }
  var width: CGFloat { get }
  var isRightToLeft: Bool { get }

  /// Shows another text by changing what differs.
  func show(_ text: NSAttributedString, selecting units: Range<Int>)
  func place(_ units: Range<Int>)
  /// Puts words over a range as if they were typed.
  func enter(_ words: String, over units: Range<Int>)
  /// Takes the characters an input method is composing as they are.
  func endComposing()
  func setTyping(_ attributes: [NSAttributedString.Key: Any])
  func takeKeyboard()
  func dropKeyboard()
  func caretRect(at unit: Int) -> CGRect
  /// One for each line the range is in.
  func rects(of units: Range<Int>) -> [CGRect]
  /// The place for a caret nearest to a point.
  func unit(at point: CGPoint) -> Int
  func revealCaret()
  func sizeChanged()
}

extension BlockTextSurface {
  var caretRect: CGRect { caretRect(at: selectedUnits.upperBound) }
  var isCaretInFirstLine: Bool { caretRect.midY <= caretRect(at: 0).maxY }
  var isCaretInLastLine: Bool { caretRect.midY >= caretRect(at: content.length).minY }

  func rect(of units: Range<Int>) -> CGRect {
    guard !units.isEmpty else { return caretRect(at: units.lowerBound) }
    let rects = rects(of: units)
    return rects.dropFirst().reduce(rects.first ?? caretRect(at: units.lowerBound)) { $0.union($1) }
  }

  /// The place in the first or last line nearest to a distance from the left edge.
  func unit(nearestTo x: CGFloat, inLastLine isLast: Bool) -> Int {
    let line = caretRect(at: isLast ? content.length : 0)
    let unit = unit(at: CGPoint(x: x, y: line.midY))
    // Past the end of a wrapped line lies the start of the next.
    guard !isLast, unit > 0, caretRect(at: unit).midY > line.maxY else { return unit }
    return (content.string as NSString).rangeOfComposedCharacterSequence(at: unit - 1).location
  }
}
