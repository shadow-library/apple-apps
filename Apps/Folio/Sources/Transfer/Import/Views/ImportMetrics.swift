import CoreGraphics

nonisolated enum ImportMetrics {
  /// A list has no height of its own, and a Mac sheet is as tall as what is in it. It is the same for every step, so that the sheet stays still.
  static var height: CGFloat? {
    #if os(macOS)
      480
    #else
      nil
    #endif
  }

  static let progressWidth: CGFloat = 320
  static let picker = CGSize(width: 340, height: 380)
}
