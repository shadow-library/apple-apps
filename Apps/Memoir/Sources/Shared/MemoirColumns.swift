import ShadowDesignSystem
import SwiftUI

/// The main column beside the inspector rail needs room for both: a regular width can still be too narrow (an iPad in portrait with the sidebar
/// open), so a screen stacks or pushes below `besideWidth`.
nonisolated enum MemoirColumns {
  static let minimumMainColumn: CGFloat = 420
  static let besideWidth = minimumMainColumn + Spacing.space5 + ShadowMetrics.inspector

  /// Whether a screen padded by `Spacing.space4` on each side and `width` wide fits both columns; nil, before it is measured, fits.
  static func fitsBeside(screenWidth width: CGFloat?) -> Bool {
    guard let width else { return true }
    return width - 2 * Spacing.space4 >= besideWidth
  }
}
