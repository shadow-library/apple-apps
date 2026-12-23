import Foundation
import Testing

@testable import ShadowReading

@Suite("Reading references", TestTimeLimit.quick)
struct ReadingReferenceTests {
  /// The manifest as readers built before references decode it.
  private struct EarlierManifest: Decodable {
    struct Character: Decodable {
      let name: String
      let appearance: String?
    }

    let version: Int
    let characters: [Character]
    let scenes: [ReadingManifest.Scene]
  }

  private func manifest(caption: String? = "At dusk", references: Bool = true) -> ReadingManifest {
    ReadingManifest(
      generatedAt: "2026-12-23T00:00:00.000Z", novel: ReadingManifest.Novel(id: "n", title: "N"),
      chapters: [ReadingManifest.Chapter(number: 1, title: "One", file: "chapters/0001.md", wordCount: 1)],
      characters: [ReadingManifest.Character(name: "Mara", appearance: "Tall", images: [ReadingManifest.Picture(file: "images/m.png")], firstChapter: 1)],
      scenes: [ReadingManifest.Scene(chapter: 1, file: "images/s.png")],
      references: references
        ? [ReadingManifest.Reference(kind: .location, name: "The Tower", description: "Old.", images: [ReadingManifest.Picture(file: "images/t.png", caption: caption)])]
        : nil)
  }

  private func revision(_ manifest: ReadingManifest, pictures: Bool = true) -> String {
    ReadingHash.revision(
      title: manifest.novel.title, author: nil, language: nil, status: nil, description: nil, tags: nil, chapters: manifest.chapters,
      pictures: pictures ? manifest.pictureTexts : [])
  }

  @Test func shouldReadBackTheReferencesItWrites() throws {
    let written = try JSONEncoder().encode(manifest())
    #expect(try JSONDecoder().decode(ReadingManifest.self, from: written) == manifest())
    #expect(ReadingManifest.currentVersion == 1)
  }

  @Test func shouldStayReadableByEarlierReaders() throws {
    let earlier = try JSONDecoder().decode(EarlierManifest.self, from: try JSONEncoder().encode(manifest()))
    #expect(earlier.version == 1)
    #expect(earlier.characters.map(\.name) == ["Mara"])
    #expect(earlier.scenes.map(\.chapter) == [1])
  }

  @Test func shouldLeaveTheMemberOutWhenThereAreNone() throws {
    let json = String(decoding: try JSONEncoder().encode(manifest(references: false)), as: UTF8.self)
    #expect(!json.contains("references"))
  }

  @Test func shouldKeepAKindItDoesNotKnow() throws {
    let kind = try JSONDecoder().decode([ReadingReferenceKind].self, from: Data(#"["vehicle","item"]"#.utf8))
    #expect(kind == [.unknown("vehicle"), .item])
  }

  @Test func shouldChangeTheRevisionWithAPictureText() {
    #expect(revision(manifest()) != revision(manifest(caption: "At dawn")))
    #expect(revision(manifest()) != revision(manifest(references: false)))
    #expect(revision(manifest(), pictures: false) == revision(manifest(references: false), pictures: false))
  }
}
