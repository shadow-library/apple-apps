import Foundation
import ShadowCore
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

/// `manifest.json` of a reading package. A reader ignores members it does not know, so a later version only adds members; `version` rises only when a member
/// changes meaning or goes.
public struct ReadingManifest: Codable, Equatable, Sendable {
  public static let format = "com.shadow.apps.novelforge.reading"
  public static let currentVersion = 1

  public struct Novel: Codable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let description: String?
    public let tags: [String]?
  }

  public struct Chapter: Codable, Equatable, Sendable {
    public let number: Int
    public let title: String
    public let file: String
    public let summary: String?
    public let wordCount: Int
  }

  public struct Picture: Codable, Equatable, Sendable {
    public let file: String
    public let caption: String?
  }

  public struct Character: Codable, Equatable, Sendable {
    public let name: String
    public let appearance: String?
    public let images: [Picture]
  }

  public struct Scene: Codable, Equatable, Sendable {
    public let chapter: Int
    public let file: String
    public let caption: String?
  }

  public let format: String
  public let version: Int
  public let generatedAt: String
  public let novel: Novel
  public let cover: String?
  public let chapters: [Chapter]
  public let characters: [Character]
  public let scenes: [Scene]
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
      entries.append(ZipEntry(name: file, data: Data(chapter.content.utf8)))
      listed.append(
        ReadingManifest.Chapter(
          number: chapter.number, title: heading(of: chapter), file: file, summary: chapter.summary?.jsTrim().nonEmpty, wordCount: wordCount(of: chapter.content)))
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
    let tags = novel.themes?.filter { !$0.isEmpty }
    let manifest = ReadingManifest(
      format: ReadingManifest.format, version: ReadingManifest.currentVersion, generatedAt: date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)),
      novel: ReadingManifest.Novel(
        id: id, title: title, description: novel.brief?.jsTrim().nonEmpty ?? novel.premise?.jsTrim().nonEmpty, tags: tags?.isEmpty == false ? tags : nil),
      cover: cover, chapters: listed, characters: characters, scenes: scenes)
    let text = try encode(manifest)
    entries.append(ZipEntry(name: "manifest.json", data: Data(text.utf8)))
    return NovelPackage(
      id: id, filename: "\(id).novel", bytes: try ZipWriter.write(entries), chapterCount: usable.count,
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
