import Foundation
import ShadowReading
import ShadowStore
import Testing

@testable import NovelForgeCore

@Suite("Reading package gallery", TestTimeLimit.standard)
struct ReadingGalleryTests {
  private let novel = UUID(uuidString: "45454545-4545-4545-8545-454545454545") ?? UUID()

  private func export(_ body: (NovelImages, VaultStore) async throws -> Void) async throws -> (package: NovelPackage, manifest: ReadingManifest) {
    let directory = FileManager.default.temporaryDirectory.appending(path: "nf-gallery-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = try NovelForgeStore.open(at: directory.appending(path: "main.sqlite"))
    _ = try await store.write { [novel] transaction in
      _ = try NovelRecord(id: novel, name: "Ember").create(in: &transaction)
      _ = try EntityRecord(novel: novel, entity: "mara", type: .known(.character), name: "Captain Mara Vell", notes: "Dies in chapter 40").create(in: &transaction)
      _ = try EntityRecord(novel: novel, entity: "tower", type: .known(.location), name: "The Harbor Tower", notes: "The vault is under it", body: "Secret", appearance: " Tall ")
        .create(in: &transaction)
      _ = try EntityRecord(novel: novel, entity: "ledger", type: .known(.item), name: "Ember Ledger").create(in: &transaction)
      _ = try EntityRecord(novel: novel, entity: "cult", type: .known(.faction), name: "Ash Cult", wikiVisibility: .known(.hidden)).create(in: &transaction)
    }
    try await body(try NovelImages(store: store), store)
    let package = try await store.exportPackage(novel: novel, includingDrafts: true)
    return (package, try JSONDecoder().decode(ReadingManifest.self, from: Data(package.manifest.utf8)))
  }

  private func finalize(_ bodies: [Int: String], in store: VaultStore) async throws {
    try await store.write { [novel] transaction in
      for (chapter, body) in bodies.sorted(by: { $0.key < $1.key }) {
        _ = try FinalChapterRecord(novel: novel, chapter: chapter, canon: Canon(body: body)).finalize(in: &transaction)
      }
    }
  }

  @Test func shouldListThePicturesOfEveryKindOfEntryWithTheChapterThatNamesIt() async throws {
    let (_, manifest) = try await export { images, store in
      try await finalize([1: "The harbor tower stood dark.", 2: "Mara climbed."], in: store)
      try await images.put(ImageFixtures.png, in: .entity("mara"), of: novel)
      try await images.put(ImageFixtures.jpeg, in: .entity("tower"), of: novel, caption: "At dusk")
      try await images.put(ImageFixtures.gif, in: .entity("ledger"), of: novel)
      try await images.put(ImageFixtures.gif, in: .entity("cult"), of: novel)
    }
    #expect(manifest.characters.map(\.firstChapter) == [2])
    let references = try #require(manifest.references)
    #expect(references.map(\.kind) == [.item, .location])
    #expect(references.map(\.name) == ["Ember Ledger", "The Harbor Tower"])
    #expect(references.map(\.firstChapter) == [2, 1])
    #expect(references.map(\.description) == [nil, "Tall"])
    #expect(references.last?.images == [ReadingManifest.Picture(file: "images/references/location-tower-1.jpg", caption: "At dusk")])
  }

  @Test func shouldKeepAuthorNotesAndHiddenEntriesOutOfThePackage() async throws {
    let (package, _) = try await export { images, store in
      try await finalize([1: "Mara."], in: store)
      for entity in ["mara", "tower", "cult"] { try await images.put(ImageFixtures.png, in: .entity(entity), of: novel) }
    }
    for secret in ["Dies in chapter 40", "The vault is under it", "Secret", "Ash Cult"] { #expect(!package.manifest.contains(secret)) }
  }

  @Test func shouldPlaceASceneWhereTheChapterNamesIt() async throws {
    var placed: ImageRecord?
    let (package, manifest) = try await export { images, store in
      let scene = try await images.put(ImageFixtures.png, in: .scene(chapter: 1), of: novel, caption: "The [gale]")
      try await images.put(ImageFixtures.jpeg, in: .scene(chapter: 1), of: novel, caption: "Unplaced")
      placed = scene
      try await finalize([1: "Before.", 2: "Wind.\n\n\(ImageMarkup.markdown(for: scene))\n\nAfter."], in: store)
    }
    let digest = ReadingHash.sha256Hex(ImageFixtures.png)
    #expect(manifest.scenes.map(\.chapter) == [1, 2])
    #expect(manifest.scenes.last?.file == "images/scenes/\(digest).png")
    let chapter = try #require(try ZipReading.entries(package.bytes).first { $0.name == "chapters/0002.md" })
    #expect(String(decoding: chapter.data, as: UTF8.self) == "Wind.\n\n![The \\[gale\\]](images/scenes/\(digest).png)\n\nAfter.")
    #expect(try !String(decoding: chapter.data, as: UTF8.self).contains(#require(placed).image))
  }

  @Test func shouldDropAPlacedImageTheNovelNoLongerHolds() async throws {
    let (package, _) = try await export { _, store in try await finalize([1: "One.\n\n![Gone](image:0000)\n\nTwo."], in: store) }
    let chapter = try #require(try ZipReading.entries(package.bytes).first { $0.name == "chapters/0001.md" })
    #expect(String(decoding: chapter.data, as: UTF8.self) == "One.\n\nTwo.")
  }

  @Test func shouldLeavePlacedImagesOutOfTheManuscript() {
    let chapter = ExportChapter(number: 1, title: "A", content: "One.\n\n![Gone](image:0000)\n\nTwo ![x](image:1) three.")
    #expect(Manuscript.markdown(of: [chapter]) == "# A\n\nOne.\n\nTwo  three.")
  }

  @Test func shouldGiveEntriesWithOneSlugAFileEach() throws {
    let art = ExportArt(references: [
      ExportReference(kind: .item, key: "a_b", name: "A", images: [ExportImage(data: ImageFixtures.png, contentType: .png)]),
      ExportReference(kind: .item, key: "a-b", name: "B", images: [ExportImage(data: ImageFixtures.png + Data([0]), contentType: .png)]),
    ])
    let package = try NovelPackage.build(novel: ExportNovel(id: novel, name: "N"), chapters: [ExportChapter(number: 1, title: nil, content: "x")], art: art)
    #expect(package.files.filter { $0.hasPrefix("images/") } == ["images/references/item-a-b-1.png", "images/references/item-a-b-1-2.png"])
  }

  @Test func shouldCountTheWordsAReaderReads() async throws {
    let body = "She *read* it.\n\n```system Status\n[Level up]\n\n| Stat | Now |\n| --- | --- |\n| Focus | 31 |\n```\n\n![A caption](image:1)\n\n***\n\nDone."
    let (_, manifest) = try await export { _, store in try await finalize([1: body], in: store) }
    #expect(manifest.chapters.first?.wordCount == 11)
  }
}
