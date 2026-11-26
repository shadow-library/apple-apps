import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public protocol ScreenshotComparing: Sendable {
  func compare(current: URL, baseline: URL, diffOutput: URL) -> ScreenshotComparison
}

public enum ScreenshotComparison: Equatable, Sendable {
  case matching
  case changed(fraction: Double, wroteDiff: Bool)
  case resized(from: PixelSize, to: PixelSize)
  case unreadable
}

public struct DiffTolerance: Equatable, Sendable {
  /// A pixel differs when any channel moved by more than this (0–255), which absorbs antialiasing and colour-space rounding.
  public var channel: UInt8
  public var fraction: Double

  public static let standard = DiffTolerance(channel: 16, fraction: 0.001)

  public init(channel: UInt8, fraction: Double) {
    self.channel = channel
    self.fraction = fraction
  }

  public func classify(differing: Int, total: Int) -> ScreenshotComparison {
    guard total > 0 else { return .unreadable }
    let share = Double(differing) / Double(total)
    return share > fraction ? .changed(fraction: share, wroteDiff: false) : .matching
  }
}

public struct RGBAImage: Equatable, Sendable {
  public let width: Int
  public let height: Int
  public var pixels: [UInt8]

  public init(width: Int, height: Int, pixels: [UInt8]) {
    precondition(pixels.count == width * height * 4, "RGBA buffer of the wrong size")
    self.width = width
    self.height = height
    self.pixels = pixels
  }

  public var size: PixelSize { PixelSize(width: width, height: height) }

  private static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

  public static func load(_ url: URL) -> RGBAImage? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
    return RGBAImage(image)
  }

  public init?(_ image: CGImage) {
    let width = image.width
    let height = image.height
    guard width > 0, height > 0 else { return nil }
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
      guard
        let context = CGContext(
          data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: Self.colorSpace,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return false }
      context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
      return true
    }
    guard drawn else { return nil }
    self.init(width: width, height: height, pixels: pixels)
  }

  public func cgImage() -> CGImage? {
    let data = Data(pixels) as CFData
    guard let provider = CGDataProvider(data: data) else { return nil }
    return CGImage(
      width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: Self.colorSpace,
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
  }

  public func writePNG(to url: URL) -> Bool {
    guard let image = cgImage(), let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return false }
    CGImageDestinationAddImage(destination, image, nil)
    return CGImageDestinationFinalize(destination)
  }
}

public struct PixelDiff: Sendable {
  public let differing: Int
  public let total: Int
  public let overlay: RGBAImage

  public static func compute(current: RGBAImage, baseline: RGBAImage, channelTolerance: UInt8) -> PixelDiff? {
    guard current.size == baseline.size else { return nil }
    var overlay = [UInt8](repeating: 0, count: current.pixels.count)
    var differing = 0
    let tolerance = Int(channelTolerance)
    current.pixels.withUnsafeBufferPointer { now in
      baseline.pixels.withUnsafeBufferPointer { before in
        overlay.withUnsafeMutableBufferPointer { out in
          var offset = 0
          while offset < now.count {
            var moved = false
            for channel in 0..<4 where abs(Int(now[offset + channel]) - Int(before[offset + channel])) > tolerance {
              moved = true
              break
            }
            if moved {
              differing += 1
              out[offset] = 255
              out[offset + 1] = 0
              out[offset + 2] = 0
            } else {
              for channel in 0..<3 { out[offset + channel] = UInt8(255 - (255 - Int(now[offset + channel])) / 4) }
            }
            out[offset + 3] = 255
            offset += 4
          }
        }
      }
    }
    return PixelDiff(differing: differing, total: current.width * current.height, overlay: RGBAImage(width: current.width, height: current.height, pixels: overlay))
  }
}

public struct PixelScreenshotComparer: ScreenshotComparing {
  public let tolerance: DiffTolerance

  public init(tolerance: DiffTolerance = .standard) {
    self.tolerance = tolerance
  }

  public func compare(current: URL, baseline: URL, diffOutput: URL) -> ScreenshotComparison {
    guard let now = RGBAImage.load(current), let before = RGBAImage.load(baseline) else { return .unreadable }
    guard let diff = PixelDiff.compute(current: now, baseline: before, channelTolerance: tolerance.channel) else { return .resized(from: before.size, to: now.size) }
    guard case .changed(let fraction, _) = tolerance.classify(differing: diff.differing, total: diff.total) else { return .matching }
    try? FileManager.default.createDirectory(at: diffOutput.deletingLastPathComponent(), withIntermediateDirectories: true)
    return .changed(fraction: fraction, wroteDiff: diff.overlay.writePNG(to: diffOutput))
  }
}
