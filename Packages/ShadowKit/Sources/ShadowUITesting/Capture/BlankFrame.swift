import CoreGraphics
import Foundation
import ImageIO

/// A frame taken before the app drew anything is one colour between the status bar and the home indicator (a simulator under load hands out such frames,
/// and two of them match).
public enum BlankFrame {
  /// The edges are left out: a simulator's status bar, or a Mac window's title bar, and its home indicator and iPad resize grabber are drawn before the
  /// app's content.
  public static let ignoredTopShare = 0.08
  public static let ignoredBottomShare = 0.04
  public static let channelTolerance = 8
  /// A share this small of other pixels still counts as blank: a stray antialiased edge, never a line of text.
  public static let strayShare = 0.0002

  public static func isBlank(png: Data) -> Bool {
    guard let source = CGImageSourceCreateWithData(png as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return false }
    return isBlank(image)
  }

  public static func isBlank(_ image: CGImage) -> Bool {
    guard let pixels = RGBAPixels(image) else { return false }
    return isBlank(pixels)
  }

  static func isBlank(_ pixels: RGBAPixels) -> Bool {
    let top = Int((Double(pixels.height) * ignoredTopShare).rounded(.up))
    let bottom = pixels.height - Int((Double(pixels.height) * ignoredBottomShare).rounded(.up))
    guard top < bottom else { return false }
    let corner = pixels.offset(x: 0, y: top)
    let centre = pixels.offset(x: pixels.width / 2, y: (top + bottom) / 2)
    return [corner, centre].contains { isUniform(pixels, rows: top..<bottom, around: $0) }
  }

  private static func isUniform(_ pixels: RGBAPixels, rows: Range<Int>, around reference: Int) -> Bool {
    let allowed = Int(Double(pixels.width * rows.count) * strayShare)
    var strays = 0
    return pixels.bytes.withUnsafeBufferPointer { bytes in
      let base = (bytes[reference], bytes[reference + 1], bytes[reference + 2])
      var offset = rows.lowerBound * pixels.width * 4
      let end = rows.upperBound * pixels.width * 4
      while offset < end {
        let matches =
          abs(Int(bytes[offset]) - Int(base.0)) <= channelTolerance && abs(Int(bytes[offset + 1]) - Int(base.1)) <= channelTolerance
          && abs(Int(bytes[offset + 2]) - Int(base.2)) <= channelTolerance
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

struct RGBAPixels {
  let width: Int
  let height: Int
  let bytes: [UInt8]

  init(width: Int, height: Int, bytes: [UInt8]) {
    self.width = width
    self.height = height
    self.bytes = bytes
  }

  init?(_ image: CGImage) {
    let width = image.width
    let height = image.height
    guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
      guard
        let context = CGContext(
          data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return false }
      context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
      return true
    }
    guard drawn else { return nil }
    self.init(width: width, height: height, bytes: bytes)
  }

  func offset(x: Int, y: Int) -> Int { (y * width + x) * 4 }
}
