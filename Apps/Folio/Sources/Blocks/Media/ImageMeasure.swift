import CoreGraphics
import FolioCore

/// How large a picture is drawn, known before it is loaded so that the page does not jump.
nonisolated enum ImageMeasure {
  /// The widths the menu offers, in thousandths of the page.
  static let choices = [250, 500, 750, 1000]
  static let narrowest: CGFloat = 48
  /// Where the size of a picture is not known.
  static let usualShape: CGFloat = 1.5

  /// A picture never set by the owner is not drawn larger than it is.
  static func size(of file: FileReference, permille: Int?, in available: CGFloat) -> CGSize {
    let shape = ratio(of: file) ?? usualShape
    let natural = file.width.map { CGFloat($0) } ?? available
    let width = permille.map { available * CGFloat($0) / 1000 } ?? min(natural, available)
    let fitted = max(min(width, available), min(narrowest, available))
    return CGSize(width: fitted, height: (fitted / shape).rounded())
  }

  /// `sides` is 2 for a centered picture, which grows on both sides of the handle that is pulled.
  static func permille(afterDragging width: CGFloat, by delta: CGFloat, sides: CGFloat = 1, in available: CGFloat) -> Int {
    guard available > 0 else { return 1000 }
    let wanted = (width + delta * sides) / available * 1000
    let stepped = (wanted / 10).rounded() * 10
    return Int(min(max(stepped, 100), 1000))
  }

  private static func ratio(of file: FileReference) -> CGFloat? {
    guard let width = file.width, let height = file.height, width > 0, height > 0 else { return nil }
    // A strip as tall as many screens is shown narrower instead.
    return max(CGFloat(width) / CGFloat(height), 0.25)
  }
}
