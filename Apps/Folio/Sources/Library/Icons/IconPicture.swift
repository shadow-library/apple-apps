import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A picture made small enough for an icon, on every device that shows it.
nonisolated struct IconPicture: Sendable {
  let data: Data
  let type: UTType
  let width: Int
  let height: Int

  static let longestSide = 512

  /// Nil when it is no picture.
  @concurrent static func shrunk(_ data: Data) async -> IconPicture? { CGImageSourceCreateWithData(data as CFData, nil).flatMap(make) }

  @concurrent static func shrunk(contentsOf url: URL) async -> IconPicture? {
    let isScoped = url.startAccessingSecurityScopedResource()
    defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
    return CGImageSourceCreateWithURL(url as CFURL, nil).flatMap(make)
  }

  private static func make(_ source: CGImageSource) -> IconPicture? {
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: longestSide,
    ]
    guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
    let isOpaque = [.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
    let type = isOpaque ? UTType.jpeg : .png
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
    guard CGImageDestinationFinalize(destination) else { return nil }
    return IconPicture(data: data as Data, type: type, width: image.width, height: image.height)
  }
}
