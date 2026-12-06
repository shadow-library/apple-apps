import Foundation
import Testing

@testable import ShadowReading

enum ManifestLiterals {
  static let old = """
    {
      "chapters" : [
        {
          "file" : "chapters/0001.md",
          "number" : 1,
          "summary" : "Start",
          "title" : "Ember",
          "wordCount" : 3
        }
      ],
      "characters" : [
        {
          "appearance" : "Tall",
          "images" : [
            {
              "caption" : "Young",
              "file" : "images/characters/aria-1.png"
            }
          ],
          "name" : "Aria"
        }
      ],
      "cover" : "images/cover.png",
      "format" : "com.shadow.apps.novelforge.reading",
      "generatedAt" : "2023-11-14T22:13:20.000Z",
      "novel" : {
        "description" : "A walk.",
        "id" : "ember-road-44444444-4444-4444-8444-444444444444",
        "tags" : [
          "loss",
          "fire"
        ],
        "title" : "Ember Road"
      },
      "scenes" : [
        {
          "caption" : "The fire",
          "chapter" : 1,
          "file" : "images/scenes/0001-1.png"
        }
      ],
      "version" : 1
    }
    """

  static let new = """
    {
      "chapters" : [
        {
          "file" : "chapters/0001.md",
          "id" : "0f1e2d3c",
          "number" : 1,
          "sha256" : "a665a45920422f9d417e4867efdc4fb8a04a1f3fff1fa07e998e86f7f7a27ae3",
          "summary" : "Start",
          "title" : "Ember",
          "wordCount" : 3
        }
      ],
      "characters" : [

      ],
      "format" : "com.shadow.apps.novelforge.reading",
      "generatedAt" : "2023-11-14T22:13:20.000Z",
      "novel" : {
        "author" : "A. Writer",
        "description" : "A walk.",
        "direction" : "rtl",
        "id" : "ember-road-44444444-4444-4444-8444-444444444444",
        "kind" : "comic",
        "language" : "en",
        "plannedChapters" : 12,
        "revision" : "feedface",
        "status" : "hiatus",
        "tags" : [
          "loss"
        ],
        "title" : "Ember Road"
      },
      "scenes" : [

      ],
      "version" : 1
    }
    """
}

@Suite("Reading manifest", TestTimeLimit.quick)
struct ReadingManifestTests {
  private func encode(_ manifest: ReadingManifest) throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    return String(decoding: try encoder.encode(manifest), as: UTF8.self)
  }

  @Test func shouldDecodeAFileWrittenBeforeTheOptionalMembers() throws {
    let manifest = try ReadingManifest.decode(from: Data(ManifestLiterals.old.utf8))
    #expect(manifest.novel.author == nil && manifest.novel.revision == nil && manifest.novel.status == nil)
    #expect(manifest.novel.effectiveKind == .text)
    #expect(manifest.chapters.first?.id == nil && manifest.chapters.first?.sha256 == nil)
    #expect(manifest.characters.first?.images.first?.caption == "Young")
  }

  @Test func shouldWriteAnOldFileBackByteForByte() throws {
    let manifest = try ReadingManifest.decode(from: Data(ManifestLiterals.old.utf8))
    #expect(try encode(manifest) == ManifestLiterals.old)
  }

  @Test func shouldRoundTripAFileWithTheOptionalMembers() throws {
    let manifest = try ReadingManifest.decode(from: Data(ManifestLiterals.new.utf8))
    #expect(manifest.novel.author == "A. Writer")
    #expect(manifest.novel.language == "en")
    #expect(manifest.novel.status == .hiatus)
    #expect(manifest.novel.plannedChapters == 12)
    #expect(manifest.novel.kind == .comic && manifest.novel.direction == .rtl)
    #expect(manifest.chapters.first?.id == "0f1e2d3c")
    #expect(try encode(manifest) == ManifestLiterals.new)
  }

  @Test func shouldKeepAStatusThisVersionDoesNotKnow() throws {
    let text = ManifestLiterals.new.replacingOccurrences(of: "\"hiatus\"", with: "\"cancelled\"")
    let manifest = try ReadingManifest.decode(from: Data(text.utf8))
    #expect(manifest.novel.status == .unknown("cancelled"))
    #expect(try encode(manifest) == text)
  }

  @Test func shouldIgnoreMembersItDoesNotKnow() throws {
    let text = ManifestLiterals.old.replacingOccurrences(of: "\"version\" : 1", with: "\"version\" : 1, \"future\" : {\"a\": [1]}")
      .replacingOccurrences(of: "\"title\" : \"Ember Road\"", with: "\"title\" : \"Ember Road\", \"mood\" : \"quiet\"")
    let manifest = try ReadingManifest.decode(from: Data(text.utf8))
    #expect(manifest.novel.title == "Ember Road")
  }

  @Test func shouldRefuseAnotherFormat() {
    let text = ManifestLiterals.old.replacingOccurrences(of: "com.shadow.apps.novelforge.reading", with: "com.example.other")
    #expect(throws: ReadingManifestError.wrongFormat("com.example.other")) { try ReadingManifest.decode(from: Data(text.utf8)) }
    #expect(throws: ReadingManifestError.wrongFormat(nil)) { try ReadingManifest.decode(from: Data("{\"version\": 1}".utf8)) }
  }

  @Test func shouldRefuseANewerMajorVersion() {
    let text = ManifestLiterals.old.replacingOccurrences(of: "\"version\" : 1", with: "\"version\" : 2")
    #expect(throws: ReadingManifestError.newerVersion(2)) { try ReadingManifest.decode(from: Data(text.utf8)) }
    let zero = ManifestLiterals.old.replacingOccurrences(of: "\"version\" : 1", with: "\"version\" : 0")
    #expect(throws: ReadingManifestError.invalidVersion(0)) { try ReadingManifest.decode(from: Data(zero.utf8)) }
  }

  @Test func shouldRefuseTextThatIsNotAManifest() {
    #expect(throws: ReadingManifestError.malformed) { try ReadingManifest.decode(from: Data("nope".utf8)) }
    #expect(throws: ReadingManifestError.malformed) { try ReadingManifest.decode(from: Data("{\"format\":\"com.shadow.apps.novelforge.reading\"}".utf8)) }
    let broken = ManifestLiterals.old.replacingOccurrences(of: "\"number\" : 1,", with: "")
    #expect(throws: ReadingManifestError.malformed) { try ReadingManifest.decode(from: Data(broken.utf8)) }
  }

  @Test func shouldHashChapterBytesAsLowercaseHex() {
    #expect(ReadingHash.sha256Hex(Data("abc".utf8)) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
  }

  @Test func shouldKeepTheRevisionForTheSameContentAndChangeItWithAnyInput() {
    let one = ReadingManifest.Chapter(number: 1, title: "A", file: "a", wordCount: 1, id: "x", sha256: "11")
    let edited = ReadingManifest.Chapter(number: 1, title: "A", file: "a", wordCount: 1, id: "x", sha256: "22")
    func revision(title: String = "T", author: String? = nil, tags: [String]? = nil, chapters: [ReadingManifest.Chapter]) -> String {
      ReadingHash.revision(title: title, author: author, language: nil, status: nil, description: nil, tags: tags, chapters: chapters)
    }
    let base = revision(chapters: [one])
    #expect(base == revision(chapters: [one]))
    #expect(base == revision(tags: [], chapters: [one]))
    #expect(base != revision(chapters: [edited]))
    #expect(base != revision(title: "U", chapters: [one]))
    #expect(base != revision(author: "Z", chapters: [one]))
    #expect(base != revision(tags: ["a"], chapters: [one]))
    #expect(base != revision(chapters: [one, edited]))
    #expect(base != revision(chapters: [ReadingManifest.Chapter(number: 1, title: "B", file: "a", wordCount: 1, id: "x", sha256: "11")]))
    #expect(base != revision(chapters: [ReadingManifest.Chapter(number: 2, title: "A", file: "a", wordCount: 1, id: "x", sha256: "11")]))
    let art = [ReadingAsset(file: "i", sha256: "z")]
    #expect(base != ReadingHash.revision(title: "T", author: nil, language: nil, status: nil, description: nil, tags: nil, chapters: [one], assets: art))
  }
}
