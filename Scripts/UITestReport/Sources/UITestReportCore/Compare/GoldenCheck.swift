import Foundation

/// Catalog's committed golden snapshots: a shot is shrunk by a whole factor to its golden's size (a Retina capture to the 1x golden), so the same page
/// matches on any display scale, then compared with a tolerance that absorbs antialiasing. Goldens are accepted from a run, never edited by hand.
public enum GoldenCheck {
  public static let tolerance = DiffTolerance(channel: 24, fraction: 0.003)
  /// The 1x size of the Mac capture's window (`CatalogSnapshot.windowSize`).
  public static let goldenSize = PixelSize(width: 1280, height: 820)

  /// A fraction is the share of pixels that moved by more than the channel tolerance, so a matching page still shows how close it came.
  public enum Result: Equatable, Sendable {
    case matching(fraction: Double)
    case accepted
    case changed(fraction: Double)
    case missingShot
    case blankShot
    case wrongSize(PixelSize)
    case unreadable

    public var isPassing: Bool {
      switch self {
      case .matching, .accepted: true
      case .changed, .missingShot, .blankShot, .wrongSize, .unreadable: false
      }
    }
  }

  public static func compare(shot: URL, golden: URL, diffOutput: URL?) -> Result {
    guard FileManager.default.fileExists(atPath: shot.path(percentEncoded: false)) else { return .missingShot }
    guard let shotImage = RGBAImage.load(shot), let goldenImage = RGBAImage.load(golden) else { return .unreadable }
    guard !BlankFrame.isBlank(shotImage) else { return .blankShot }
    guard let normalized = shrink(shotImage, to: goldenImage.size) else { return .wrongSize(shotImage.size) }
    guard let diff = PixelDiff.compute(current: normalized, baseline: goldenImage, channelTolerance: tolerance.channel) else { return .wrongSize(normalized.size) }
    let fraction = Double(diff.differing) / Double(max(diff.total, 1))
    guard case .changed = tolerance.classify(differing: diff.differing, total: diff.total) else { return .matching(fraction: fraction) }
    if let diffOutput {
      try? FileManager.default.createDirectory(at: diffOutput.deletingLastPathComponent(), withIntermediateDirectories: true)
      _ = diff.overlay.writePNG(to: diffOutput)
    }
    return .changed(fraction: fraction)
  }

  /// Writes the shot at the golden size; a blank or oddly sized shot is refused, so a bad capture never becomes a golden.
  public static func accept(shot: URL, as golden: URL) -> Result {
    guard FileManager.default.fileExists(atPath: shot.path(percentEncoded: false)) else { return .missingShot }
    guard let image = RGBAImage.load(shot) else { return .unreadable }
    guard !BlankFrame.isBlank(image) else { return .blankShot }
    guard let normalized = shrink(image, to: goldenSize) else { return .wrongSize(image.size) }
    try? FileManager.default.createDirectory(at: golden.deletingLastPathComponent(), withIntermediateDirectories: true)
    return normalized.writePNG(to: golden) ? .accepted : .unreadable
  }

  /// Averages each `factor` × `factor` block; nil unless the image is the target size times a whole factor.
  public static func shrink(_ image: RGBAImage, to size: PixelSize) -> RGBAImage? {
    guard size.width > 0, size.height > 0, image.width % size.width == 0, image.height % size.height == 0 else { return nil }
    let factor = image.width / size.width
    guard factor >= 1, image.height / size.height == factor else { return nil }
    guard factor > 1 else { return image }
    var pixels = [UInt8](repeating: 0, count: size.width * size.height * 4)
    let area = factor * factor
    image.pixels.withUnsafeBufferPointer { source in
      for y in 0..<size.height {
        for x in 0..<size.width {
          var sums = (0, 0, 0, 0)
          for dy in 0..<factor {
            var offset = ((y * factor + dy) * image.width + x * factor) * 4
            for _ in 0..<factor {
              sums.0 += Int(source[offset])
              sums.1 += Int(source[offset + 1])
              sums.2 += Int(source[offset + 2])
              sums.3 += Int(source[offset + 3])
              offset += 4
            }
          }
          let target = (y * size.width + x) * 4
          pixels[target] = UInt8(sums.0 / area)
          pixels[target + 1] = UInt8(sums.1 / area)
          pixels[target + 2] = UInt8(sums.2 / area)
          pixels[target + 3] = UInt8(sums.3 / area)
        }
      }
    }
    return RGBAImage(width: size.width, height: size.height, pixels: pixels)
  }
}
