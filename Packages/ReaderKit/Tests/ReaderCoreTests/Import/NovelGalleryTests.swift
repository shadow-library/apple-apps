import Foundation
import ShadowReading
import Testing

@testable import ReaderCore

@Suite("Novel gallery", TestTimeLimit.quick)
struct NovelGalleryTests {
  private typealias F = ReaderStoreFixture

  private static func image(_ seed: UInt8) -> Data { SiteImage.png(seed) }

  /// A package with every kind of picture: one portrait shared by two characters, a place, an item of a kind this version does not know and a scene placed
  /// in the text by its listed path.
  private static func entries(captions: String = "The lamp room", references: Bool = true, revision: String? = nil) throws -> [TestZipEntry] {
    let chapter = "# One\n\nShe looked up.\n\n![The gale](../images/gale.png)\n\n| Stat | Value |\n|---|---|\n| STR | 12 |"
    let files: [(String, Data)] = [
      ("images/mara.png", image(1)), ("images/twin.png", image(1)), ("images/tower.png", image(2)), ("images/lamp.png", image(3)), ("images/gale.png", image(4)),
    ]
    let pictures = [
      ReadingManifest.Reference(
        kind: .location, name: "The Tower", description: "Ninety-one steps.", images: [ReadingManifest.Picture(file: "images/tower.png", caption: captions)], firstChapter: 1),
      ReadingManifest.Reference(kind: .unknown("vehicle"), name: "The Skiff", images: [ReadingManifest.Picture(file: "images/lamp.png")], firstChapter: 9),
      ReadingManifest.Reference(kind: .item, name: "Lost", images: [ReadingManifest.Picture(file: "images/missing.png")]),
    ]
    let manifest = ReadingManifest(
      generatedAt: "2026-12-01T00:00:00.000Z", novel: ReadingManifest.Novel(id: "gallery-novel", title: "Gallery", revision: revision),
      chapters: [
        ReadingManifest.Chapter(number: 1, title: "One", file: "chapters/0001.md", wordCount: 3, id: "one", sha256: ReadingHash.sha256Hex(Data(chapter.utf8)))
      ],
      characters: [
        ReadingManifest.Character(name: "Mara", appearance: "Salt-stained coat", images: [ReadingManifest.Picture(file: "images/mara.png")]),
        ReadingManifest.Character(name: "Her twin", images: [ReadingManifest.Picture(file: "images/twin.png", caption: "At dusk")]),
        ReadingManifest.Character(name: "Teo", images: []),
      ], scenes: [ReadingManifest.Scene(chapter: 1, file: "images/gale.png", caption: "The gale")], references: references ? pictures : nil)
    return [TestZipEntry(name: "manifest.json", data: try JSONEncoder().encode(manifest)), TestZipEntry(name: "chapters/0001.md", data: Data(chapter.utf8))]
      + files.map { TestZipEntry(name: $0.0, data: $0.1) }
  }

  private static func add(_ entries: [TestZipEntry], to harness: ImportHarness) async throws -> ContentListing {
    let package = try NovelFileReader.read(try TestZip.write(entries))
    _ = try await harness.importer.apply(package, preview: try await harness.importer.preview(package))
    return try await harness.reads.listing(of: try F.novel("gallery-novel"))
  }

  @Test func shouldKeepEveryEntryThatHasAPictureEvenWhenTwoShareOne() async throws {
    try await ImportHarness.withStores { harness in
      let listing = try await Self.add(try Self.entries(), to: harness)
      let gallery = listing.gallery
      #expect(gallery.map(\.name) == ["Mara", "Her twin", "The Tower", "The Skiff"])
      #expect(gallery.map(\.kind) == [.known(.character), .known(.character), .known(.location), .unknown("vehicle")])
      #expect(gallery[0].description == "Salt-stained coat")
      #expect(gallery[0].pictures.map(\.image.sha256) == gallery[1].pictures.map(\.image.sha256))
      #expect(gallery[1].pictures.map(\.caption) == ["At dusk"])
      #expect(gallery[2].pictures.map(\.caption) == ["The lamp room"])
      #expect(gallery.map(\.firstChapter) == [nil, nil, 1, 9])
      #expect(listing.images.count { $0.role == .known(.character) } == 1)
      #expect(listing.images.first { $0.role == .known(.character) }?.files == ["images/mara.png", "images/twin.png"])
      for item in gallery { for picture in item.pictures { #expect(try await !harness.reads.data(of: picture.image).isEmpty) } }
    }
  }

  @Test func shouldResolveAPictureTheTextNamesByItsListedPath() async throws {
    try await ImportHarness.withStores { harness in
      let listing = try await Self.add(try Self.entries(), to: harness)
      let scene = try #require(listing.images.first { $0.role == .known(.scene) })
      let markdown = try await harness.reads.markdown(of: try F.chapter("one"), in: try F.novel("gallery-novel")).text
      let document = try MarkdownParser(localImageIDs: Set(listing.images.flatMap(\.references))).chapter(markdown)
      #expect(document.blocks.flatMap(\.images).map(\.source) == [.local(id: "images/gale.png")])
      #expect(scene.references == [scene.sha256.hex, "images/gale.png"])
    }
  }

  @Test func shouldReplaceTheGalleryAndRetireItsPicturesOnUpdate() async throws {
    try await ImportHarness.withStores { harness in
      let first = try await Self.add(try Self.entries(), to: harness)
      let recaptioned = try await Self.add(try Self.entries(captions: "Seen from the quay"), to: harness)
      #expect(first.book?.revision != recaptioned.book?.revision)
      #expect(recaptioned.gallery[2].pictures.map(\.caption) == ["Seen from the quay"])
      let cleared = try await Self.add(try Self.entries(references: false), to: harness)
      #expect(cleared.gallery.map(\.name) == ["Mara", "Her twin"])
      #expect(!cleared.images.contains { $0.role == .known(.reference) })
    }
  }

  @Test func shouldCountGalleryPicturesInStorageAndRemoveThemWithTheDownload() async throws {
    try await ImportHarness.withStores { harness in
      let novel = try F.novel("gallery-novel")
      let listing = try await Self.add(try Self.entries(), to: harness)
      let images = listing.images.reduce(0) { $0 + $1.byteCount }
      let chapters = listing.chapters.reduce(0) { $0 + $1.record.byteCount }
      #expect(try await harness.reads.storageSize(of: novel) == images + chapters)
      _ = try await ContentRemoval.removeDownload(of: novel, in: harness.stores)
      #expect(try await harness.reads.listing(of: novel).gallery.isEmpty)
    }
  }

  @Test func shouldShowCharacterPicturesOfANovelImportedBeforeGalleries() throws {
    let novel = try F.novel()
    let images = ["Mara", "Mara", "Teo"].enumerated().map { index, name in
      BookImageRecord(novel: novel, role: .known(.character), sha256: .of(Self.image(UInt8(index * 10))), contentType: "image/png", byteCount: 1, caption: name, position: index)
    }
    let listing = ContentListing(book: BookRecord(novel: novel, title: "Old", chapters: []), chapters: [], images: images)
    #expect(listing.gallery.map(\.name) == ["Mara", "Teo"])
    #expect(listing.gallery.map(\.pictures.count) == [2, 1])
  }

  @Test func shouldCutAnOverlongDescriptionInsteadOfRefusingTheFile() throws {
    let manifest = """
      {"format":"\(ReadingManifest.format)","version":1,"generatedAt":"x","novel":{"id":"n","title":"T"},"chapters":[{"number":1,"title":"","file":"1.md","wordCount":1}],
       "characters":[{"name":"Mara","appearance":"\(String(repeating: "a", count: 9_000))","images":[{"file":"m.png"}]}],"scenes":[]}
      """
    let package = try NovelFileReader.read(
      try TestZip.write([
        TestZipEntry(name: "manifest.json", data: Data(manifest.utf8)), TestZipEntry(name: "1.md", data: Data("Hi".utf8)), TestZipEntry(name: "m.png", data: Self.image(1)),
      ]))
    #expect(package.gallery.first?.description?.count == 4_000)
  }

  @Test func shouldBringCaptionsPathsAndTheGalleryFromACatalog() async throws {
    try await UpdateHarness.run { harness in
      var novel = SiteNovel()
      novel.images = [
        SiteImage(role: "reference", data: Self.image(1), file: "images/tower.png", caption: "By night"),
        SiteImage(role: "scene", chapter: "chapter-1", data: Self.image(2), file: "images/gale.png", caption: "The gale"),
      ]
      novel.gallery = [
        NovelManifest.GalleryEntry(kind: "location", name: "The Tower", description: "Old.\nTall.", firstChapter: try F.chapter("chapter-2"), images: ["image-0", "gone"]),
        NovelManifest.GalleryEntry(kind: "character", role: "male lead", name: "Tom", images: ["image-0"]),
        NovelManifest.GalleryEntry(kind: "character", role: "rival", name: "Gale", images: ["image-0"]),
      ]
      try harness.site.publish([novel])
      try await harness.followAndDownload(novel)
      let listing = try await harness.listing(novel)
      let entry = try #require(listing.gallery.first)
      #expect(entry.name == "The Tower" && entry.description == "Old.\nTall." && entry.firstChapter == 2)
      #expect(entry.pictures.map(\.caption) == ["By night"])
      #expect(listing.gallery.map(\.role) == [nil, .known(.maleLead), .unknown("rival")])
      #expect(listing.images.first { $0.role == .known(.scene) }?.caption == "The gale")
      #expect(listing.images.first { $0.role == .known(.scene) }?.files == ["images/gale.png"])

      let changed = novel.with {
        $0.revision = "rev-2"
        $0.images[0].caption = "By day"
      }
      try harness.site.publish([changed])
      _ = try await harness.engine().check()
      let engine = harness.engine()
      _ = try await engine.apply(try await engine.update(for: try F.novel(novel.id)))
      #expect(try await harness.listing(novel).gallery.first?.pictures.map(\.caption) == ["By day"])
    }
  }
}
