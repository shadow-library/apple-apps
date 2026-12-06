import CoreGraphics
import Foundation
import ImageIO
import OSLog
import UniformTypeIdentifiers

nonisolated struct CoverDiskCache: Sendable {
  static let standardLimit = 128 * 1024 * 1024
  private static let log = Logger(subsystem: "com.shadow.apps.reader", category: "covers")
  private static let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .fileSizeKey]

  let directory: URL
  var limit = Self.standardLimit
  var recency = CoverRecency()

  static var standard: CoverDiskCache {
    CoverDiskCache(directory: URL.cachesDirectory.appending(path: "Covers", directoryHint: .isDirectory))
  }

  @concurrent
  func image(for key: CoverCacheKey) async -> CGImage? {
    let url = directory.appending(path: key.fileName, directoryHint: .notDirectory)
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    else { return nil }
    await recency.touch(key.fileName)
    return image
  }

  @concurrent
  func store(_ image: CGImage, for key: CoverCacheKey) async {
    do {
      guard let data = key.encoding.encode(image) else { return }
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      try data.write(to: directory.appending(path: key.fileName, directoryHint: .notDirectory), options: .atomic)
      await recency.touch(key.fileName)
      await evict()
    } catch {
      Self.log.error("cover cache write failed: \((error as NSError).code, privacy: .public)")
    }
  }

  @concurrent
  func size() async -> Int {
    files().reduce(0) { $0 + $1.bytes }
  }

  @concurrent
  func clear() async {
    await recency.reset()
    guard FileManager.default.fileExists(atPath: directory.path(percentEncoded: false)) else { return }
    do {
      try FileManager.default.removeItem(at: directory)
    } catch {
      Self.log.error("cover cache clear failed: \((error as NSError).code, privacy: .public)")
    }
  }

  /// Recency is kept in memory rather than in file dates, which would be a required-reason API; a file not used since launch counts as the oldest.
  private func evict() async {
    let files = files()
    var total = files.reduce(0) { $0 + $1.bytes }
    guard total > limit else { return }
    var ranked = [(file: CachedFile, rank: Int)]()
    for file in files { ranked.append((file, await recency.rank(file.url.lastPathComponent))) }
    ranked.sort { ($0.rank, $0.file.url.lastPathComponent) < ($1.rank, $1.file.url.lastPathComponent) }
    for (file, _) in ranked {
      guard total > limit else { return }
      do {
        try FileManager.default.removeItem(at: file.url)
        total -= file.bytes
      } catch {
        Self.log.error("cover cache eviction failed: \((error as NSError).code, privacy: .public)")
      }
    }
  }

  private func files() -> [CachedFile] {
    guard let urls = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: Self.keys) else { return [] }
    return urls.map { url in
      let values = try? url.resourceValues(forKeys: Set(Self.keys))
      return CachedFile(url: url, bytes: values?.totalFileAllocatedSize ?? values?.fileSize ?? 0)
    }
  }
}

private nonisolated struct CachedFile {
  let url: URL
  let bytes: Int
}

actor CoverRecency {
  private var clock = 0
  private var uses: [String: Int] = [:]

  func touch(_ name: String) {
    clock += 1
    uses[name] = clock
  }

  func rank(_ name: String) -> Int { uses[name] ?? 0 }

  func reset() { uses.removeAll() }
}

nonisolated enum CoverEncoding: Sendable {
  case png
  case jpeg

  static let jpegQuality = 0.82

  var fileExtension: String {
    switch self {
    case .png: "png"
    case .jpeg: "jpg"
    }
  }

  func encode(_ image: CGImage) -> Data? {
    let output = NSMutableData()
    let type = self == .png ? UTType.png : UTType.jpeg
    guard let destination = CGImageDestinationCreateWithData(output, type.identifier as CFString, 1, nil) else { return nil }
    let options: [CFString: Any] = self == .jpeg ? [kCGImageDestinationLossyCompressionQuality: Self.jpegQuality] : [:]
    CGImageDestinationAddImage(destination, image, options as CFDictionary)
    guard CGImageDestinationFinalize(destination) else { return nil }
    return output as Data
  }
}

nonisolated enum CoverBitmapDecoder {
  @concurrent
  static func downsample(_ data: Data, toFill pixels: CoverPixels) async -> CGImage? {
    guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
    let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
    let width = properties?[kCGImagePropertyPixelWidth] as? Int ?? 0
    let height = properties?[kCGImagePropertyPixelHeight] as? Int ?? 0
    guard width > 0, height > 0 else { return nil }
    let fill = max(Double(pixels.width) / Double(width), Double(pixels.height) / Double(height))
    let longest = Int((Double(max(width, height)) * min(fill, 1)).rounded(.up))
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true,
      kCGImageSourceThumbnailMaxPixelSize: max(1, longest),
    ]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
  }
}
