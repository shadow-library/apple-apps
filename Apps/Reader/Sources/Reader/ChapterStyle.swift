import Foundation
import ReaderCore
import ShadowReading

nonisolated struct ChapterImage: Sendable {
  let id: String
  let data: Data
  let caption: String?
}

nonisolated struct ChapterSource: Sendable {
  let chapter: ChapterID
  let number: Int
  let title: String
  let sha256: ContentDigest
  let document: ChapterDocument
  let images: [String: ChapterImage]
  let scenes: [ChapterImage]
  let placedImages: Set<String>

  init(
    chapter: ChapterID, number: Int, title: String, sha256: ContentDigest, document: ChapterDocument, images: [String: ChapterImage] = [:], scenes: [ChapterImage] = []
  ) {
    self.chapter = chapter
    self.number = number
    self.title = title
    self.sha256 = sha256
    self.document = document
    self.images = images
    self.scenes = scenes
    placedImages = Set(
      document.blocks.flatMap(\.images).compactMap { image in
        guard case .local(let id) = image.source else { return nil }
        return images[id]?.id
      })
  }
}

nonisolated struct ChapterStyle: Hashable, Sendable {
  private static let rightToLeftLanguages: Set<String> = ["ar", "arc", "ckb", "dv", "fa", "he", "ks", "ku", "ps", "sd", "ug", "ur", "yi"]

  let appearance: ReadingAppearance
  let pointSize: Double
  let direction: TextDirection
  let language: String?
  let palette: ReaderPalette

  init(appearance: ReadingAppearance, baseSize: Double, direction: TextDirection, language: String?, palette: ReaderPalette) {
    self.appearance = appearance
    pointSize = appearance.pointSize(base: baseSize)
    self.direction = direction
    self.language = language
    self.palette = palette
  }

  var layoutKey: String {
    [appearance.layoutFingerprint, String(Int((pointSize * 100).rounded())), direction.rawValue, language ?? ""].joined(separator: "|")
  }

  var renderKey: String { "\(layoutKey)|\(palette.hashValue)" }

  static func == (lhs: ChapterStyle, rhs: ChapterStyle) -> Bool {
    lhs.layoutKey == rhs.layoutKey && lhs.palette == rhs.palette
  }

  func hash(into hasher: inout Hasher) {
    hasher.combine(layoutKey)
    hasher.combine(palette)
  }

  var isRightToLeft: Bool { direction == .rtl }

  static func direction(of book: BookRecord?) -> TextDirection {
    if let known = book?.direction?.known { return known }
    guard let language = book?.language?.lowercased() else { return .ltr }
    let primary = language.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? language
    return rightToLeftLanguages.contains(primary) ? .rtl : .ltr
  }
}
