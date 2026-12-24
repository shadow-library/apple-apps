import CoreGraphics
import ShadowDesignSystem

nonisolated enum LibraryMetrics {
  /// A list has no height of its own, and a Mac sheet is as tall as what is in it.
  static var sheetListHeight: CGFloat? {
    #if os(macOS)
      360
    #else
      nil
    #endif
  }

  static let homeWidth: CGFloat = 960
}
