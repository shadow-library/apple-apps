import Foundation
import ImageIO
import NovelForgeCore
import UniformTypeIdentifiers

nonisolated enum ImageEncoderError: Error, Equatable {
  case unreadable
  case tooLarge
}

nonisolated enum ImageEncoder {
  static let maximumPixels = 2048
  static let quality = 0.85

  @concurrent
  static func encode(_ source: Data) async throws(ImageEncoderError) -> Data {
    try encoded(source)
  }

  static func encoded(_ source: Data) throws(ImageEncoderError) -> Data {
    guard let type = ImageContentType(sniffing: source), let reader = CGImageSourceCreateWithData(source as CFData, nil) else { throw .unreadable }
    if type == .gif {
      guard source.count <= NovelImages.maximumBytes else { throw .tooLarge }
      return source
    }
    let properties = CGImageSourceCopyPropertiesAtIndex(reader, 0, nil) as? [CFString: Any]
    let width = properties?[kCGImagePropertyPixelWidth] as? Int ?? 0
    let height = properties?[kCGImagePropertyPixelHeight] as? Int ?? 0
    guard width > 0, height > 0 else { throw .unreadable }
    if max(width, height) <= maximumPixels, type == .jpeg || type == .png, source.count <= NovelImages.maximumBytes { return source }

    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: min(maximumPixels, max(width, height)),
    ]
    guard let image = CGImageSourceCreateThumbnailAtIndex(reader, 0, options as CFDictionary) else { throw .unreadable }
    let hasAlpha = ![CGImageAlphaInfo.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
    let output = NSMutableData()
    let format = hasAlpha ? UTType.png : UTType.jpeg
    guard let destination = CGImageDestinationCreateWithData(output, format.identifier as CFString, 1, nil) else { throw .unreadable }
    CGImageDestinationAddImage(destination, image, hasAlpha ? nil : [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
    guard CGImageDestinationFinalize(destination) else { throw .unreadable }
    guard output.length <= NovelImages.maximumBytes else { throw .tooLarge }
    return output as Data
  }

  @concurrent
  static func thumbnail(of url: URL, maximumPixels: Int) async -> CGImage? {
    guard let reader = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: maximumPixels,
    ]
    return CGImageSourceCreateThumbnailAtIndex(reader, 0, options as CFDictionary)
  }
}
