import CoreGraphics
import CoreText
import Foundation
import ImageIO
import ShadowSync
import UniformTypeIdentifiers

/// The pictures of a document, each read when its sheet is drawn and let go after the last one that shows it. Photos stay compressed, so a file with hundreds of them
/// does not fill the memory.
nonisolated final class PrintPictureBook {
  private struct Use {
    var count = 0
    /// The longest side it is drawn at, in points.
    var side: CGFloat = 0
  }

  /// Dots to the point: sharp on paper, and a fraction of what a camera records.
  private static let density: CGFloat = 3

  private let urls: [BlobID: URL]
  private var uses: [BlobID: Use] = [:]
  private var kept: [BlobID: CGImage] = [:]

  init(_ urls: [BlobID: URL], sheets: [[SheetMark]]) {
    self.urls = urls
    for mark in sheets.joined() {
      guard case .picture(let blob, _, let offset, _) = mark.shape else { continue }
      var use = uses[blob] ?? Use()
      use.count += 1
      // A cover shows a band of a picture that may be much taller than it is wide.
      use.side = max(use.side, max(mark.frame.width, mark.frame.height) * (offset == nil ? 1 : 2))
      uses[blob] = use
    }
  }

  /// Once for each mark that shows it.
  func next(_ blob: BlobID) -> CGImage? {
    guard var use = uses[blob] else { return nil }
    use.count -= 1
    uses[blob] = use
    let image = kept[blob] ?? urls[blob].flatMap { Self.read($0, side: use.side) }
    kept[blob] = use.count > 0 ? image : nil
    return image
  }

  /// How large each picture is, turned the right way up. Those that cannot be drawn are left out.
  static func sizes(of urls: [BlobID: URL]) -> [BlobID: CGSize] {
    urls.compactMapValues { url in
      guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
        let width = (facts[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue, let height = (facts[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
        width > 0, height > 0
      else { return nil }
      let isTurned = ((facts[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1) >= 5
      return isTurned ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
    }
  }

  private static func read(_ url: URL, side: CGFloat) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: Int((side * density).rounded(.up)),
    ]
    guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
    let type = CGImageSourceGetType(source).flatMap { UTType($0 as String) }
    let isPhoto = type.map { $0.conforms(to: .jpeg) || $0.conforms(to: .heic) || $0.conforms(to: .heif) } ?? false
    return isPhoto ? compressed(image) ?? image : image
  }

  /// A PDF keeps a picture made from JPEG data as that data, and any other as every one of its dots.
  private static func compressed(_ image: CGImage) -> CGImage? {
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
    guard CGImageDestinationFinalize(destination), let provider = CGDataProvider(data: data) else { return nil }
    return CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
  }
}
