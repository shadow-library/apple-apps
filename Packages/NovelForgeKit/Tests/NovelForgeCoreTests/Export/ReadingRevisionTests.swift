import Foundation
import ShadowReading
import Testing

@testable import NovelForgeCore

@Suite("Reading revision", TestTimeLimit.quick)
struct ReadingRevisionTests {
  private let novel = ExportNovel(id: UUID(uuidString: "55555555-5555-4555-8555-555555555555") ?? UUID(), name: "Ember", title: "Ember Road", brief: "A walk.", themes: ["loss"])

  private func chapters(second: String = "Four five.") -> [ExportChapter] {
    [ExportChapter(number: 1, title: "Ember", content: "One two three.", id: "aa"), ExportChapter(number: 2, title: nil, content: second, id: "bb")]
  }

  private func manifest(_ chapters: [ExportChapter], at seconds: TimeInterval) throws -> ReadingManifest {
    let package = try NovelPackage.build(novel: novel, chapters: chapters, at: Date(timeIntervalSince1970: seconds))
    return try ReadingManifest.decode(from: Data(package.manifest.utf8))
  }

  @Test func shouldKeepTheRevisionWhenTheSameContentIsExportedAtAnotherTime() throws {
    let first = try manifest(chapters(), at: 1_700_000_000)
    let later = try manifest(chapters(), at: 1_800_000_000)
    #expect(first.generatedAt != later.generatedAt)
    #expect(first.novel.revision == later.novel.revision)
    #expect(first.novel.revision != nil)
  }

  @Test func shouldChangeTheChapterHashAndTheRevisionWhenAChapterIsEdited() throws {
    let before = try manifest(chapters(), at: 1_700_000_000)
    let after = try manifest(chapters(second: "Four five six."), at: 1_700_000_000)
    #expect(before.chapters[0].sha256 == after.chapters[0].sha256)
    #expect(before.chapters[1].sha256 != after.chapters[1].sha256)
    #expect(before.novel.revision != after.novel.revision)
  }

  @Test func shouldLeaveOutMembersTheModelDoesNotHold() throws {
    let package = try NovelPackage.build(novel: novel, chapters: chapters(), at: Date(timeIntervalSince1970: 1_700_000_000))
    for member in ["author", "language", "status", "plannedChapters", "\"kind\"", "direction"] {
      #expect(!package.manifest.contains(member), "\(member)")
    }
  }

  @Test func shouldOmitTheIdOfAChapterThatHasNone() throws {
    let package = try NovelPackage.build(novel: novel, chapters: [ExportChapter(number: 1, title: nil, content: "Text.")], at: Date(timeIntervalSince1970: 0))
    let manifest = try ReadingManifest.decode(from: Data(package.manifest.utf8))
    #expect(manifest.chapters.first?.id == nil)
    #expect(manifest.chapters.first?.sha256 == ReadingHash.sha256Hex(Data("Text.".utf8)))
  }

  @Test func shouldChangeTheRevisionWhenOnlyAChapterTitleChanges() throws {
    let before = try manifest(chapters(), at: 0)
    let renamed = [ExportChapter(number: 1, title: "Cinder", content: "One two three.", id: "aa"), chapters()[1]]
    let after = try manifest(renamed, at: 0)
    #expect(before.chapters[0].sha256 == after.chapters[0].sha256)
    #expect(before.novel.revision != after.novel.revision)
  }

  @Test func shouldChangeTheRevisionWhenACoverIsAddedOrChanged() throws {
    func revision(_ cover: Data?) throws -> String? {
      let art = ExportArt(cover: cover.map { ExportImage(data: $0, contentType: .png) })
      let package = try NovelPackage.build(novel: novel, chapters: chapters(), art: art, at: Date(timeIntervalSince1970: 0))
      return try ReadingManifest.decode(from: Data(package.manifest.utf8)).novel.revision
    }
    let none = try revision(nil)
    let first = try revision(Data([1, 2, 3]))
    #expect(none != first)
    #expect(first != (try revision(Data([1, 2, 4]))))
    #expect(first == (try revision(Data([1, 2, 3]))))
  }
}
