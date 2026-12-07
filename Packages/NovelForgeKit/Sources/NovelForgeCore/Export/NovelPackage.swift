import Foundation
import ShadowCore
import ShadowReading
import ShadowText

public struct NovelPackage: Sendable, Equatable {
  public let id: String
  public let filename: String
  public let bytes: Data
  public let chapterCount: Int
  public let imageCount: Int
  public let missingImages: Int
  public let manifest: String
  public let files: [String]
}

extension NovelPackage {
  /// Chapters with no text are left out; a package of none is EXP_001. Chapter files come first, then images, then `manifest.json`, so a reader that streams the
  /// archive has the text before the art.
  public static func build(novel: ExportNovel, chapters: [ExportChapter], art: ExportArt = .none, at date: Date = Date()) throws(ExportError) -> NovelPackage {
    let usable = chapters.filter { !$0.content.jsTrim().isEmpty }.sorted { $0.number < $1.number }
    guard !usable.isEmpty else { throw .noChapters }

    var entries = [ZipEntry]()
    var listed = [ReadingManifest.Chapter]()
    var files = [Int: String]()
    for chapter in usable {
      let file = "chapters/\(paddedNumber(chapter.number)).md"
      files[chapter.number] = file
      let data = Data(chapter.content.utf8)
      entries.append(ZipEntry(name: file, data: data))
      listed.append(
        ReadingManifest.Chapter(
          number: chapter.number, title: heading(of: chapter), file: file, summary: chapter.summary?.jsTrim().nonEmpty, wordCount: wordCount(of: chapter.content),
          id: chapter.id, sha256: ReadingHash.sha256Hex(data)))
    }

    var cover: String?
    if let image = art.cover {
      cover = "images/cover.\(image.contentType.fileExtension)"
      entries.append(ZipEntry(name: cover ?? "", data: image.data))
    }

    var characters = [ReadingManifest.Character]()
    for character in art.characters where !character.images.isEmpty {
      let slug = slug(of: character.key).nonEmpty ?? "character"
      var pictures = [ReadingManifest.Picture]()
      for (index, image) in character.images.enumerated() {
        let file = "images/characters/\(slug)-\(index + 1).\(image.contentType.fileExtension)"
        entries.append(ZipEntry(name: file, data: image.data))
        pictures.append(ReadingManifest.Picture(file: file, caption: image.caption?.jsTrim().nonEmpty))
      }
      characters.append(ReadingManifest.Character(name: character.name, appearance: character.appearance?.jsTrim().nonEmpty, images: pictures))
    }

    var scenes = [ReadingManifest.Scene]()
    for (index, scene) in art.scenes.sorted(by: { $0.chapter < $1.chapter }).enumerated() where files[scene.chapter] != nil {
      let file = "images/scenes/\(paddedNumber(scene.chapter))-\(index + 1).\(scene.image.contentType.fileExtension)"
      entries.append(ZipEntry(name: file, data: scene.image.data))
      scenes.append(ReadingManifest.Scene(chapter: scene.chapter, file: file, caption: scene.image.caption?.jsTrim().nonEmpty))
    }

    let title = novel.title?.jsTrim().nonEmpty ?? novel.name
    let id = "\(slug(of: title).nonEmpty ?? "novel")-\(novel.id.uuidString.lowercased())"
    let tags = novel.themes?.filter { !$0.isEmpty }.nonEmpty
    let description = novel.brief?.jsTrim().nonEmpty ?? novel.premise?.jsTrim().nonEmpty
    let assets = entries.filter { !$0.name.hasPrefix("chapters/") }.map { ReadingAsset(file: $0.name, sha256: ReadingHash.sha256Hex($0.data)) }
    let manifest = ReadingManifest(
      format: ReadingManifest.format, version: ReadingManifest.currentVersion, generatedAt: date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)),
      novel: ReadingManifest.Novel(
        id: id, title: title, description: description, tags: tags,
        revision: ReadingHash.revision(title: title, author: nil, language: nil, status: nil, description: description, tags: tags, chapters: listed, assets: assets)),
      cover: cover, chapters: listed, characters: characters, scenes: scenes)
    let text = try encode(manifest)
    entries.append(ZipEntry(name: "manifest.json", data: Data(text.utf8)))
    return NovelPackage(
      id: id, filename: "\(id).shadownovel", bytes: try ZipWriter.write(entries), chapterCount: usable.count,
      imageCount: entries.count - usable.count - 1, missingImages: art.missing, manifest: text, files: entries.map(\.name))
  }

  private static func encode(_ manifest: ReadingManifest) throws(ExportError) -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    do {
      return String(decoding: try encoder.encode(manifest), as: UTF8.self)
    } catch {
      throw .archiveNameInvalid("manifest.json")
    }
  }

  private static func wordCount(of text: String) -> Int {
    text.split(whereSeparator: \.isWhitespace).count
  }

  private static func paddedNumber(_ number: Int) -> String {
    let digits = String(number)
    return String(repeating: "0", count: max(0, 4 - digits.count)) + digits
  }

  private static func heading(of chapter: ExportChapter) -> String {
    chapter.title?.jsTrim().nonEmpty ?? "Chapter \(chapter.number)"
  }

  static func slug(of value: String) -> String {
    var slug = ""
    var pendingBreak = false
    for scalar in value.jsToLowerCase().unicodeScalars {
      guard (scalar.value >= 0x61 && scalar.value <= 0x7A) || (scalar.value >= 0x30 && scalar.value <= 0x39) else {
        pendingBreak = true
        continue
      }
      if pendingBreak && !slug.isEmpty { slug += "-" }
      pendingBreak = false
      slug.unicodeScalars.append(scalar)
    }
    return slug
  }
}

extension String {
  fileprivate var nonEmpty: String? { isEmpty ? nil : self }
}

extension Array {
  fileprivate var nonEmpty: [Element]? { isEmpty ? nil : self }
}
