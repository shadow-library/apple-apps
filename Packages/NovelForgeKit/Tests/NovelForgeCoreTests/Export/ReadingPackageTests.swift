import Foundation
import ShadowReading
import ShadowStore
import Testing

@testable import NovelForgeCore

@Suite("Reading package", TestTimeLimit.standard)
struct ReadingPackageTests {
  private let novel = UUID(uuidString: "44444444-4444-4444-8444-444444444444") ?? UUID()
  private let date = Date(timeIntervalSince1970: 1_700_000_000)

  private func store(in directory: URL) async throws -> VaultStore {
    let store = try NovelForgeStore.open(at: directory.appending(path: "main.sqlite"))
    _ = try await store.write { transaction in
      _ = try NovelRecord(id: novel, name: "Ember", title: "Ember Road", brief: "A walk.", themes: ["loss", "fire"]).create(in: &transaction)
      _ = try EntityRecord(novel: novel, entity: "aria", type: .known(.character), name: "Aria", appearance: "Tall").create(in: &transaction)
      _ = try EntityRecord(novel: novel, entity: "veil", type: .known(.character), name: "Veil", wikiVisibility: .known(.hidden)).create(in: &transaction)
      _ = try FinalChapterRecord(novel: novel, chapter: 1, canon: Canon(title: "Ember", body: "One two three.", summary: "Start")).finalize(in: &transaction)
      _ = try FinalChapterRecord(novel: novel, chapter: 2, canon: Canon(body: "Four five.")).finalize(in: &transaction)
    }
    return store
  }

  private func withDirectory(_ body: (URL) async throws -> Void) async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: "nf-reading-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try await body(directory)
  }

  @Test func shouldCarryTheCoverPortraitsAndScenesWithTheDetailsAReaderShows() async throws {
    try await withDirectory { directory in
      let store = try await store(in: directory)
      let images = try NovelImages(store: store)
      try await images.put(ImageFixtures.png, in: .cover, of: novel)
      try await images.put(ImageFixtures.jpeg, in: .entity("aria"), of: novel, caption: "Young")
      try await images.put(ImageFixtures.gif, in: .entity("aria"), of: novel, caption: "Older")
      try await images.put(ImageFixtures.png, in: .scene(chapter: 2), of: novel, caption: "The fire")

      let package = try await store.exportPackage(novel: novel, includingDrafts: true, at: date)
      let manifest = try JSONDecoder().decode(ReadingManifest.self, from: Data(package.manifest.utf8))
      #expect(manifest.novel.title == "Ember Road")
      #expect(manifest.novel.description == "A walk.")
      #expect(manifest.novel.tags == ["loss", "fire"])
      #expect(manifest.cover == "images/cover.png")
      #expect(manifest.chapters.map(\.title) == ["Ember", "Chapter 2"])
      #expect(manifest.chapters.first?.summary == "Start")
      #expect(manifest.chapters.first?.wordCount == 3)
      #expect(manifest.characters.map(\.name) == ["Aria"])
      #expect(manifest.characters.first?.appearance == "Tall")
      #expect(manifest.characters.first?.images.map(\.caption) == ["Young", "Older"])
      #expect(manifest.characters.first?.images.map(\.file) == ["images/characters/aria-1.jpg", "images/characters/aria-2.gif"])
      #expect(manifest.scenes.map(\.chapter) == [2])
      #expect(package.imageCount == 4)
      #expect(package.missingImages == 0)

      let archive = try ZipReading.entries(package.bytes)
      #expect(archive.first { $0.name == "images/cover.png" }?.data == ImageFixtures.png)
      #expect(archive.first { $0.name == "images/characters/aria-2.gif" }?.data == ImageFixtures.gif)
      #expect(Set(package.files).count == package.files.count)
    }
  }

  @Test func shouldKeepAHiddenCharactersPortraitOutOfTheReadersCopy() async throws {
    try await withDirectory { directory in
      let store = try await store(in: directory)
      try await NovelImages(store: store).put(ImageFixtures.png, in: .entity("veil"), of: novel)
      let package = try await store.exportPackage(novel: novel, includingDrafts: true, at: date)
      let manifest = try JSONDecoder().decode(ReadingManifest.self, from: Data(package.manifest.utf8))
      #expect(manifest.characters.isEmpty)
      #expect(package.imageCount == 0)
    }
  }

  @Test func shouldCountAnImageThisDeviceDoesNotHoldAndGoOn() async throws {
    try await withDirectory { directory in
      let store = try await store(in: directory)
      let images = try NovelImages(store: store)
      try await images.put(ImageFixtures.png, in: .cover, of: novel)
      let cover = try #require(try await images.images(of: novel).first)
      try FileManager.default.removeItem(at: try #require(cover.localURL))
      let package = try await store.exportPackage(novel: novel, includingDrafts: true, at: date)
      #expect(package.missingImages == 1)
      #expect(package.chapterCount == 2)
      #expect(try JSONDecoder().decode(ReadingManifest.self, from: Data(package.manifest.utf8)).cover == nil)
    }
  }

  @Test func shouldReplaceTheCoverAndRefuseWhatIsNotAnImage() async throws {
    try await withDirectory { directory in
      let store = try await store(in: directory)
      let images = try NovelImages(store: store)
      try await images.put(ImageFixtures.png, in: .cover, of: novel)
      try await images.put(ImageFixtures.jpeg, in: .cover, of: novel)
      let held = try await images.images(of: novel)
      #expect(held.count == 1)
      #expect(held.first?.record.contentType == "image/jpeg")
      await #expect(throws: ImageError.unsupportedFormat) { try await images.put(Data("text".utf8), in: .cover, of: novel) }
      await #expect(throws: ImageError.entityNotFound("nobody")) { try await images.put(ImageFixtures.png, in: .entity("nobody"), of: novel) }
      await #expect(throws: ImageError.chapterOutOfRange(0)) { try await images.put(ImageFixtures.png, in: .scene(chapter: 0), of: novel) }
      let stranger = UUID()
      await #expect(throws: ImageError.novelNotFound(stranger)) { try await images.put(ImageFixtures.png, in: .cover, of: stranger) }
    }
  }

  @Test func shouldRemoveAnImageFromTheListing() async throws {
    try await withDirectory { directory in
      let store = try await store(in: directory)
      let images = try NovelImages(store: store)
      let record = try await images.put(ImageFixtures.png, in: .scene(chapter: 1), of: novel)
      try await images.remove(record)
      #expect(try await images.images(of: novel).isEmpty)
    }
  }

  @Test func shouldStampEveryChapterWithAStableIdAndTheHashOfItsFile() async throws {
    try await withDirectory { directory in
      let store = try await store(in: directory)
      let first = try await store.exportPackage(novel: novel, includingDrafts: true, at: date)
      let second = try await store.exportPackage(novel: novel, includingDrafts: true, at: date.addingTimeInterval(3600))
      let manifest = try JSONDecoder().decode(ReadingManifest.self, from: Data(first.manifest.utf8))
      let again = try JSONDecoder().decode(ReadingManifest.self, from: Data(second.manifest.utf8))
      let archive = try ZipReading.entries(first.bytes)
      for chapter in manifest.chapters {
        let file = try #require(archive.first { $0.name == chapter.file })
        #expect(chapter.sha256 == ReadingHash.sha256Hex(file.data))
        #expect(chapter.id?.isEmpty == false)
        #expect(UUID(uuidString: chapter.id ?? "") != nil)
      }
      #expect(Set(manifest.chapters.compactMap(\.id)).count == 2)
      #expect(manifest.chapters.map(\.id) == again.chapters.map(\.id))
      #expect(manifest.novel.revision == again.novel.revision)
      #expect(manifest.novel.revision?.count == 64)
      #expect(manifest.generatedAt != again.generatedAt)
    }
  }
}
