import CoreGraphics
import Foundation

public enum RevealDirection: String, Sendable, Equatable {
  case towardsEnd
  case towardsStart
}

public enum RevealPolicy {
  public static let defaultMaximumScrolls = 16
  static let travelFraction: CGFloat = 0.35
  static let leadingInset: CGFloat = 10
  /// A scroll sent while the screen is still settling after a change can move nothing, so a scroll that moved nothing is tried again before the search
  /// turns or ends.
  static let stallRetries = 1
  static let settleDelay: TimeInterval = 0.5

  static func isClear(_ frame: CGRect, in area: CGRect) -> Bool { !frame.isEmpty && area.contains(CGPoint(x: frame.midX, y: frame.midY)) }

  static func direction(of frame: CGRect?, in area: CGRect, searchingTowardsEnd: Bool) -> RevealDirection {
    guard let frame, !frame.isEmpty else { return searchingTowardsEnd ? .towardsEnd : .towardsStart }
    return frame.midY > area.midY ? .towardsEnd : .towardsStart
  }
}
