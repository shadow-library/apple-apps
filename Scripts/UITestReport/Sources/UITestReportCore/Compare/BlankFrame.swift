import Foundation

/// The Catalog harness's check for a frame taken before the page drew: one colour between the status bar or title bar and the home indicator. It mirrors
/// `ShadowUITesting.BlankFrame`, which flows use in the test runner; this package builds on its own, without ShadowKit.
public enum BlankFrame {
  public static let ignoredTopShare = 0.08
  public static let ignoredBottomShare = 0.04
  public static let channelTolerance = 8
  public static let strayShare = 0.0002

  public static func isBlank(_ image: RGBAImage) -> Bool {
    let top = Int((Double(image.height) * ignoredTopShare).rounded(.up))
    let bottom = image.height - Int((Double(image.height) * ignoredBottomShare).rounded(.up))
    guard top < bottom else { return false }
    let corner = top * image.width * 4
    let centre = (((top + bottom) / 2) * image.width + image.width / 2) * 4
    return [corner, centre].contains { isUniform(image, rows: top..<bottom, around: $0) }
  }

  private static func isUniform(_ image: RGBAImage, rows: Range<Int>, around reference: Int) -> Bool {
    let allowed = Int(Double(image.width * rows.count) * strayShare)
    var strays = 0
    return image.pixels.withUnsafeBufferPointer { bytes in
      var offset = rows.lowerBound * image.width * 4
      let end = rows.upperBound * image.width * 4
      while offset < end {
        var matches = true
        for channel in 0..<3 where abs(Int(bytes[offset + channel]) - Int(bytes[reference + channel])) > channelTolerance {
          matches = false
          break
        }
        if !matches {
          strays += 1
          if strays > allowed { return false }
        }
        offset += 4
      }
      return true
    }
  }
}
