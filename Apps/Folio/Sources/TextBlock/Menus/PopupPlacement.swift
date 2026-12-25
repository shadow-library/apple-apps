import CoreGraphics

/// Where a menu or a bar goes beside the words it belongs to. Everything is in one space that runs down; the Mac turns its screen over first.
nonisolated struct PopupPlacement: Equatable {
  enum Side {
    case above, below
  }

  let side: Side
  let frame: CGRect

  static let gap: CGFloat = 6

  /// The preferred side as long as `height` fits there, else the one with more room.
  static func side(for height: CGFloat, beside anchor: CGRect, in area: CGRect, preferring side: Side) -> Side {
    let (above, below) = (room(side: .above, of: anchor, in: area), room(side: .below, of: anchor, in: area))
    let (wanted, other): (CGFloat, CGFloat) = side == .above ? (above, below) : (below, above)
    guard wanted < height, other > wanted else { return side }
    return side == .above ? .below : .above
  }

  /// How high something on that side can be.
  static func room(side: Side, of anchor: CGRect, in area: CGRect) -> CGFloat {
    max(side == .above ? anchor.minY - gap - area.minY : area.maxY - anchor.maxY - gap, 0)
  }

  init(_ size: CGSize, on side: Side, of anchor: CGRect, in area: CGRect, isRightToLeft: Bool = false) {
    let width = min(size.width, area.width)
    let height = min(size.height, max(Self.room(side: side, of: anchor, in: area), 0))
    let wanted = isRightToLeft ? anchor.maxX - width : anchor.minX
    let x = min(max(wanted, area.minX), area.maxX - width)
    self.side = side
    frame = CGRect(x: x, y: side == .above ? anchor.minY - Self.gap - height : anchor.maxY + Self.gap, width: width, height: height)
  }

  /// Where the keyboard begins. Its frame is zero until the window was laid out with it, and with a keyboard of another maker it can leave out the bar above the keys.
  /// A keyboard that floats takes nothing, and neither does the bar that floats with it.
  static func top(ofKeyboard keyboard: CGRect, with bar: CGRect?, in window: CGRect) -> CGFloat {
    // One that is put away has a place and no height.
    let top = keyboard == .zero ? window.maxY : keyboard.minY
    guard let bar, bar.height > 0, keyboard == .zero ? bar.minY > window.minY : bar.maxY >= top - 1 else { return top }
    return min(top, bar.minY)
  }

  /// Words that were scrolled out of sight take their menu with them.
  static func isShown(_ anchor: CGRect, in area: CGRect) -> Bool { anchor.maxY > area.minY && anchor.minY < area.maxY }
}
