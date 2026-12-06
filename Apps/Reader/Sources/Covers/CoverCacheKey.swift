import CryptoKit
import Foundation
import ReaderCore
import ShadowDesignSystem

nonisolated struct CoverPixels: Hashable, Sendable {
  static let bucket: CGFloat = 16

  let width: Int
  let height: Int

  init(width: Int, height: Int) {
    self.width = max(1, width)
    self.height = max(1, height)
  }

  init(points width: CGFloat, scale: CGFloat) {
    let bucketed = (max(width, 1) / Self.bucket).rounded(.up) * Self.bucket
    let scale = max(scale, 1)
    self.init(width: Int((bucketed * scale).rounded()), height: Int((bucketed * CoverAspect.heightPerWidth * scale).rounded()))
  }
}

nonisolated enum CoverAspect {
  static let ratio: CGFloat = 3.0 / 4.0
  static let heightPerWidth: CGFloat = 4.0 / 3.0
}

nonisolated struct CoverCacheKey: Hashable, Sendable {
  enum Origin: String, Sendable {
    case supplied
    case catalog
    case generated
  }

  let origin: Origin
  let identity: String
  let pixels: CoverPixels

  static func artwork(_ artwork: CoverArtwork, origin: Origin, pixels: CoverPixels) -> CoverCacheKey {
    CoverCacheKey(origin: origin, identity: artwork.digest, pixels: pixels)
  }

  static let paletteFingerprint: String = {
    let channels = CoverPalette.all.flatMap { pair in [pair.ground, pair.ink, pair.accent, pair.tint, pair.onTint] }.map { token in
      let rgba = token.light
      return "\(rgba.red),\(rgba.green),\(rgba.blue),\(rgba.alpha)"
    }
    return SHA256.hash(data: Data(channels.joined(separator: ";").utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
  }()

  static func generated(_ spec: GenericCoverSpec, pixels: CoverPixels) -> CoverCacheKey {
    let title = spec.title
    let parts = [
      "v\(GeneratedCover.drawingVersion)", paletteFingerprint, spec.layout.rawValue, String(spec.paletteIndex), spec.ornament.rawValue, title.lines.joined(separator: "\u{1E}"),
      String(title.scale), title.isTruncated ? "1" : "0", title.isVertical ? "1" : "0", spec.author,
    ]
    return CoverCacheKey(origin: .generated, identity: parts.joined(separator: "\u{1F}"), pixels: pixels)
  }

  var fileName: String {
    let text = [origin.rawValue, identity, "\(pixels.width)x\(pixels.height)"].joined(separator: "\u{1F}")
    return SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined() + "." + encoding.fileExtension
  }

  var encoding: CoverEncoding {
    switch origin {
    case .generated: .png
    case .supplied, .catalog: .jpeg
    }
  }
}
