import Foundation
import ShadowReading

@testable import ReaderCore

struct FixtureChapter {
  var number: Int
  var title: String
  var text: String
  var id: String?
  var hashed = true
  var file: String?

  static func numbered(_ number: Int, _ text: String) -> FixtureChapter {
    FixtureChapter(number: number, title: "Chapter \(number)", text: text, id: "chapter-\(number)")
  }
}

enum FixtureImages {
  static let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, 0x01])
  static let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46, 0x00, 0x01])
  static let gif = Data(Array("GIF89a".utf8) + [0x01, 0x00, 0x01, 0x00])
  static let text = Data("not an image at all".utf8)
}

struct NovelFixture {
  var id = "salt-and-static-3f1c"
  var title = "Salt & Static"
  var author: String? = "Ines Okafor"
  var tags: [String]? = ["sci-fi", "sea"]
  var status: ReadingStatus? = .ongoing
  var chapters: [FixtureChapter] = [.numbered(1, "# The Salt Road\n\nThe lamp flickered twice."), .numbered(2, "# Static\n\nThe radio hissed at dawn.")]
  var cover: Data? = FixtureImages.png
  var characters: [(name: String, image: Data)] = [("Mara", FixtureImages.jpeg)]
  var scenes: [(chapter: Int, image: Data)] = [(2, FixtureImages.gif)]
  var revision: String?
  var declaresRevision = true
  var format = ReadingManifest.format
  var version = ReadingManifest.currentVersion
  var method = TestZipEntry.Method.stored
  var folder = ""

  static func old() -> NovelFixture {
    var fixture = NovelFixture()
    fixture.chapters = fixture.chapters.map { chapter in
      var old = chapter
      old.id = nil
      old.hashed = false
      return old
    }
    fixture.status = nil
    fixture.declaresRevision = false
    fixture.author = nil
    return fixture
  }

  func chapterFile(_ chapter: FixtureChapter) -> String {
    chapter.file ?? "chapters/\(String(format: "%04d", chapter.number)).md"
  }

  var manifest: ReadingManifest {
    let listed = chapters.map { chapter in
      ReadingManifest.Chapter(
        number: chapter.number, title: chapter.title, file: chapterFile(chapter), wordCount: chapter.text.split(whereSeparator: \.isWhitespace).count,
        id: chapter.id, sha256: chapter.hashed ? ReadingHash.sha256Hex(Data(chapter.text.utf8)) : nil)
    }
    let pictures = characters.enumerated().map { index, character in
      ReadingManifest.Character(name: character.name, images: [ReadingManifest.Picture(file: "images/characters/\(character.name.lowercased())-\(index + 1).jpg")])
    }
    let scenes = scenes.enumerated().map { index, scene in
      ReadingManifest.Scene(chapter: scene.chapter, file: "images/scenes/\(String(format: "%04d", scene.chapter))-\(index + 1).gif", caption: "Dawn")
    }
    return ReadingManifest(
      format: format, version: version, generatedAt: "2026-12-01T00:00:00.000Z",
      novel: ReadingManifest.Novel(
        id: id, title: title, tags: tags, author: author, status: status,
        revision: declaresRevision
          ? revision ?? ReadingHash.revision(title: title, author: author, language: nil, status: status, description: nil, tags: tags, chapters: listed) : nil),
      cover: cover == nil ? nil : "images/cover.png", chapters: listed, characters: pictures, scenes: scenes)
  }

  func entries() throws -> [TestZipEntry] {
    var entries = chapters.map { TestZipEntry(name: folder + chapterFile($0), data: Data($0.text.utf8), method: method) }
    let manifest = manifest
    if let cover, let file = manifest.cover { entries.append(TestZipEntry(name: folder + file, data: cover)) }
    for (character, image) in zip(manifest.characters, characters) { entries.append(TestZipEntry(name: folder + character.images[0].file, data: image.image)) }
    for (scene, image) in zip(manifest.scenes, scenes) { entries.append(TestZipEntry(name: folder + scene.file, data: image.image)) }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    entries.append(TestZipEntry(name: folder + "manifest.json", data: try encoder.encode(manifest), method: method))
    return entries
  }

  func data() throws -> Data {
    try TestZip.write(try entries())
  }

  func package() throws -> ReadingPackage {
    try NovelFileReader.read(try data())
  }

  func with(_ change: (inout NovelFixture) -> Void) -> NovelFixture {
    var copy = self
    change(&copy)
    return copy
  }
}
