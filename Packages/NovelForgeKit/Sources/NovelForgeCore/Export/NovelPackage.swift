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
  /// archive has the text before the art. An image a chapter places goes in under its digest, and the chapter's text names that file.
  public static func build(novel: ExportNovel, chapters: [ExportChapter], art: ExportArt = .none, at date: Date = Date()) throws(ExportError) -> NovelPackage {
    let usable = chapters.filter { !$0.content.jsTrim().isEmpty }.sorted { $0.number < $1.number }
    guard !usable.isEmpty else { throw .noChapters }

    let mentions = EntityMentions(chapters: usable)
    let placements = placements(in: usable)
    var pictures = PackagePictures()
    let cover = art.cover.map { pictures.add($0, named: "images/cover") }

    var characters = [ReadingManifest.Character]()
    for character in art.characters where !character.images.isEmpty {
      let images = pictures.add(character.images, folder: "characters", slug: slug(of: character.key).nonEmpty ?? "character")
      characters.append(
        ReadingManifest.Character(
          name: character.name, appearance: character.appearance?.jsTrim().nonEmpty, images: images,
          firstChapter: mentions.firstChapter(naming: character.name, isCharacter: true)))
    }

    var references = [ReadingManifest.Reference]()
    for reference in art.references where !reference.images.isEmpty {
      let images = pictures.add(reference.images, folder: "references", slug: "\(reference.kind.rawValue)-\(slug(of: reference.key).nonEmpty ?? "entry")")
      references.append(
        ReadingManifest.Reference(
          kind: reference.kind, name: reference.name, description: reference.description?.jsTrim().nonEmpty, images: images,
          firstChapter: mentions.firstChapter(naming: reference.name, isCharacter: false)))
    }

    var scenes = [ReadingManifest.Scene]()
    let listedScenes = art.scenes.map { ExportScene(chapter: $0.image.key.flatMap { placements[$0] } ?? $0.chapter, image: $0.image) }.sorted { $0.chapter < $1.chapter }
    for (index, scene) in listedScenes.enumerated() where usable.contains(where: { $0.number == scene.chapter }) {
      let isPlaced = scene.image.key.map { placements[$0] != nil } ?? false
      let name = isPlaced ? ReadingHash.sha256Hex(scene.image.data) : "\(paddedNumber(scene.chapter))-\(index + 1)"
      let isNew = !pictures.holds("images/scenes/\(name)", scene.image)
      let file = pictures.add(scene.image, named: "images/scenes/\(name)")
      if isNew { scenes.append(ReadingManifest.Scene(chapter: scene.chapter, file: file, caption: scene.image.caption?.jsTrim().nonEmpty)) }
    }

    var entries = [ZipEntry]()
    var listed = [ReadingManifest.Chapter]()
    for chapter in usable {
      let file = "chapters/\(paddedNumber(chapter.number)).md"
      let text = pictures.placing(in: chapter.content)
      let data = Data(text.utf8)
      entries.append(ZipEntry(name: file, data: data))
      listed.append(
        ReadingManifest.Chapter(
          number: chapter.number, title: heading(of: chapter), file: file, summary: chapter.summary?.jsTrim().nonEmpty, wordCount: ReadingWords.count(in: text),
          id: chapter.id, sha256: ReadingHash.sha256Hex(data)))
    }
    entries += pictures.entries

    let title = novel.title?.jsTrim().nonEmpty ?? novel.name
    let id = "\(slug(of: title).nonEmpty ?? "novel")-\(novel.id.uuidString.lowercased())"
    let tags = novel.themes?.filter { !$0.isEmpty }.nonEmpty
    let description = novel.brief?.jsTrim().nonEmpty ?? novel.premise?.jsTrim().nonEmpty
    let assets = pictures.entries.map { ReadingAsset(file: $0.name, sha256: ReadingHash.sha256Hex($0.data)) }
    let pictureTexts = ReadingManifest.pictureTexts(characters: characters, references: references, scenes: scenes)
    let revision = ReadingHash.revision(
      title: title, author: nil, language: nil, status: nil, description: description, tags: tags, chapters: listed, assets: assets, pictures: pictureTexts)
    let manifest = ReadingManifest(
      generatedAt: date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)),
      novel: ReadingManifest.Novel(id: id, title: title, description: description, tags: tags, revision: revision), cover: cover, chapters: listed, characters: characters,
      scenes: scenes, references: references.nonEmpty)
    let text = try encode(manifest)
    entries.append(ZipEntry(name: "manifest.json", data: Data(text.utf8)))
    return NovelPackage(
      id: id, filename: "\(id).shadownovel", bytes: try ZipWriter.write(entries), chapterCount: usable.count,
      imageCount: pictures.entries.count, missingImages: art.missing, manifest: text, files: entries.map(\.name))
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

  /// The first chapter that places each image.
  private static func placements(in chapters: [ExportChapter]) -> [String: Int] {
    chapters.reduce(into: [:]) { placed, chapter in
      for image in ImageMarkup.images(in: chapter.content) where placed[image] == nil { placed[image] = chapter.number }
    }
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
