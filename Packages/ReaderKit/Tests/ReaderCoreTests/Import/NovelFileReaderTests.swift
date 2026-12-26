import Foundation
import ShadowReading
import Testing

@testable import ReaderCore

@Suite("Novel file reader", TestTimeLimit.quick)
struct NovelFileReaderTests {
  private func expectRefusal(_ expected: ReaderImportError, limits: ImportLimits = .standard, _ data: () throws -> Data) throws {
    let bytes = try data()
    #expect(throws: expected) { try NovelFileReader.read(bytes, limits: limits) }
  }

  @Test func shouldReadTheChaptersImagesAndDetailsOfAReadingCopy() throws {
    let fixture = NovelFixture()
    let package = try fixture.package()
    #expect(package.novel == NovelID("salt-and-static-3f1c"))
    #expect(package.title == "Salt & Static")
    #expect(package.author == "Ines Okafor")
    #expect(package.tags == ["sci-fi", "sea"])
    #expect(package.publicationStatus == .known(.ongoing))
    #expect(package.contentKind == .known(.text))
    #expect(package.revision == fixture.manifest.novel.revision)
    #expect(package.chapters.map(\.number) == [1, 2])
    #expect(package.chapters.map(\.sourceID) == [ChapterID("chapter-1"), ChapterID("chapter-2")])
    #expect(package.chapters.allSatisfy { $0.isVerified })
    #expect(package.chapters[1].markdown == Data(fixture.chapters[1].text.utf8))
    #expect(package.chapters[1].sha256 == ContentDigest(ReadingHash.sha256Hex(Data(fixture.chapters[1].text.utf8))))
    #expect(package.images.map(\.role) == [.cover, .character, .scene])
    #expect(package.images.map(\.type) == [.png, .jpeg, .gif])
    #expect(package.images[1].caption == "Mara")
    #expect(package.images[2].chapterNumber == 2)
    #expect(package.cover?.data == FixtureImages.png)
    #expect(package.warnings.isEmpty)
  }

  @Test func shouldReadDeflatedEntriesAndAManifestInsideOneFolder() throws {
    let fixture = NovelFixture().with {
      $0.method = .deflated
      $0.folder = "Salt & Static/"
    }
    var entries = try fixture.entries()
    entries.append(TestZipEntry(name: "__MACOSX/Salt & Static/._manifest.json", data: Data([0, 1, 2])))
    let package = try NovelFileReader.read(try TestZip.write(entries))
    #expect(package.chapters.map(\.markdown) == fixture.chapters.map { Data($0.text.utf8) })
    #expect(package.images.count == 3)
  }

  @Test func shouldReadAnOldFileWithoutIdsOrChecksumsAndComputeAStableRevision() throws {
    let fixture = NovelFixture.old()
    let first = try fixture.package()
    #expect(first.chapters.allSatisfy { $0.sourceID == nil && !$0.isVerified })
    #expect(first.warnings == [.usesNumberIdentity, .unverifiedChapters(count: 2)])
    #expect(try fixture.package().revision == first.revision)
    let edited = try fixture.with { $0.chapters[1].text += " Again." }.package()
    #expect(edited.revision != first.revision)
  }

  @Test func shouldRefuseANovelForgeProjectArchive() throws {
    try expectRefusal(.projectArchiveRefused) {
      try TestZip.write([
        TestZipEntry(name: "project.json", data: Data(#"{"format":"com.shadow.apps.novelforge.project","version":1}"#.utf8)),
        TestZipEntry(name: "blobs/ab.png", data: FixtureImages.png),
      ])
    }
    try expectRefusal(.projectArchiveRefused) { try NovelFixture().with { $0.format = NovelFileReader.projectArchiveFormat }.data() }
  }

  @Test func shouldRefuseFilesThatAreNotReadingCopies() throws {
    try expectRefusal(.notAReadingCopy) { Data("plain text, not a zip".utf8) }
    try expectRefusal(.notAReadingCopy) { try TestZip.write([TestZipEntry(name: "chapters/0001.md", data: Data("# One".utf8))]) }
    try expectRefusal(.notAReadingCopy) { try NovelFixture().with { $0.format = "com.example.other" }.data() }
    try expectRefusal(.unreadable("the manifest does not decode")) { try TestZip.write([TestZipEntry(name: "manifest.json", data: Data("{".utf8))]) }
  }

  @Test func shouldSayThatAFileCutShortIsDamaged() throws {
    let whole = try NovelFixture().data()
    let directory = try ReaderStoreFixture.temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appending(path: "salt.shadownovel")
    try whole.prefix(whole.count / 2).write(to: url)

    try expectRefusal(.unreadable("the archive is cut short")) { Data(whole.prefix(whole.count / 2)) }
    #expect(throws: ReaderImportError.unreadable("the archive is cut short")) { try NovelFileReader.read(contentsOf: url) }
  }

  @Test func shouldRefuseAManifestNewerThanThisApp() throws {
    try expectRefusal(.newerThanThisApp(version: ReadingManifest.currentVersion + 1)) { try NovelFixture().with { $0.version += 1 }.data() }
  }

  @Test func shouldRefuseSymbolicLinksAndPathsThatLeaveThePackage() throws {
    let fixture = NovelFixture()
    for name in ["../escape.md", "/etc/passwd", "chapters/../../x.md", "C:/x.md", "chapters\\0001.md", "chapters//0001.md"] {
      try expectRefusal(.unsafeEntry(name)) { try TestZip.write(try fixture.entries() + [TestZipEntry(name: name, data: Data("x".utf8))]) }
    }
    try expectRefusal(.unsafeEntry("images/link")) {
      try TestZip.write(try fixture.entries() + [TestZipEntry(name: "images/link", data: Data("/etc/passwd".utf8), isSymbolicLink: true)])
    }
    let traversing = fixture.manifest
    let escaped = ReadingManifest(
      generatedAt: traversing.generatedAt, novel: traversing.novel,
      chapters: [ReadingManifest.Chapter(number: 1, title: "One", file: "../chapters/0001.md", wordCount: 1)])
    try expectRefusal(.unsafeEntry("../chapters/0001.md")) {
      try TestZip.write([
        TestZipEntry(name: "chapters/0001.md", data: Data("# One".utf8)), TestZipEntry(name: "manifest.json", data: try JSONEncoder().encode(escaped)),
      ])
    }
  }

  @Test func shouldRefuseEntriesListedTwice() throws {
    let entries = try NovelFixture().entries()
    try expectRefusal(.unreadable("an entry name is listed twice")) { try TestZip.write(entries + [entries[0]]) }
    try expectRefusal(.unsafeEntry("chapters/0001.md")) { try TestZip.write(entries + [TestZipEntry(name: "Chapters/0001.md", data: Data("x".utf8))]) }
  }

  @Test func shouldRefuseAChapterWhoseBytesDoNotMatchItsChecksum() throws {
    let fixture = NovelFixture()
    var entries = try fixture.entries()
    entries[1] = TestZipEntry(name: entries[1].name, data: Data("# Static\n\nSomeone changed this.".utf8))
    try expectRefusal(.hashMismatch(chapter: 2)) { try TestZip.write(entries) }
  }

  @Test func shouldReportAChapterTheFileDoesNotHold() throws {
    let entries = try NovelFixture().entries()
    try expectRefusal(.missingChapter(number: 1)) { try TestZip.write(Array(entries.dropFirst())) }
  }

  @Test func shouldRefuseOversizedContentBeforeInflatingIt() throws {
    let bomb = NovelFixture().with {
      $0.chapters = [FixtureChapter(number: 1, title: "Zeros", text: String(repeating: "0", count: 3 * 1024 * 1024), id: "z", hashed: false)]
      $0.method = .deflated
    }
    let compressed = try bomb.data()
    #expect(compressed.count < 64 * 1024)
    try expectRefusal(.tooLarge(.chapter(number: 1))) { compressed }
    try expectRefusal(.tooLarge(.total), limits: ImportLimits(totalBytes: 1_024)) { compressed }
    try expectRefusal(.tooLarge(.archive), limits: ImportLimits(archiveBytes: 1_024)) { compressed }
    try expectRefusal(.tooLarge(.archive), limits: ImportLimits(entries: 2)) { try NovelFixture().data() }
    try expectRefusal(.tooLarge(.manifest), limits: ImportLimits(manifestBytes: 16)) { try NovelFixture().data() }
  }

  @Test func shouldKeepReadingWhenImagesAreMissingUnsupportedOrTooLarge() throws {
    let fixture = NovelFixture().with { $0.characters = [("Mara", FixtureImages.text)] }
    var entries = try fixture.entries().filter { !$0.name.hasPrefix("images/scenes/") }
    entries = entries.map { $0.name == "images/cover.png" ? TestZipEntry(name: $0.name, data: FixtureImages.png + Data(count: 64)) : $0 }
    let package = try NovelFileReader.read(try TestZip.write(entries), limits: ImportLimits(imageBytes: 32))
    #expect(package.images.isEmpty)
    #expect(
      package.warnings == [
        .imageTooLarge(file: "images/cover.png"), .unsupportedImage(file: "images/characters/mara-1.jpg"), .missingImage(file: "images/scenes/0002-1.gif"),
      ])
    #expect(package.chapters.count == 2)
  }

  @Test func shouldRefuseManifestsThatContradictThemselves() throws {
    try expectRefusal(.unreadable("chapter 1 is listed twice")) {
      try NovelFixture().with {
        $0.chapters[1].number = 1
        $0.chapters[1].file = "chapters/extra.md"
      }.data()
    }
    try expectRefusal(.unreadable("two chapters share the id chapter-1")) { try NovelFixture().with { $0.chapters[1].id = "chapter-1" }.data() }
    try expectRefusal(.unreadable("the novel has no title")) { try NovelFixture().with { $0.title = "  " }.data() }
    try expectRefusal(.unreadable("the reading copy holds no chapters")) { try NovelFixture().with { $0.chapters = [] }.data() }
  }

  private func repeating(_ image: Data, times: Int) throws -> Data {
    let fixture = NovelFixture().with {
      $0.cover = nil
      $0.characters = []
      $0.scenes = []
    }
    let base = fixture.manifest
    let scenes = (0..<times).map { _ in ReadingManifest.Scene(chapter: 1, file: "images/scenes/one.gif") }
    let manifest = ReadingManifest(generatedAt: base.generatedAt, novel: base.novel, chapters: base.chapters, scenes: scenes)
    let entries =
      try fixture.entries().filter { $0.name != "manifest.json" } + [
        TestZipEntry(name: "images/scenes/one.gif", data: image, method: .deflated), TestZipEntry(name: "manifest.json", data: try JSONEncoder().encode(manifest)),
      ]
    return try TestZip.write(entries)
  }

  @Test func shouldReadAnImageListedManyTimesOnceAndKeepItOnce() throws {
    let image = FixtureImages.gif + Data(count: 1024 * 1024)
    let package = try NovelFileReader.read(try repeating(image, times: 1_500), limits: ImportLimits(totalBytes: 4 * 1024 * 1024))
    #expect(package.images.count == 1)
    #expect(package.images.first?.data == image)
    try expectRefusal(.tooLarge(.images)) { try repeating(FixtureImages.gif, times: ImportLimits.standard.images + 1) }
  }

  @Test func shouldRefuseEntryNamesWithInvisibleCharactersOrThatCollideOnceNormalized() throws {
    let entries = try NovelFixture().entries()
    try expectRefusal(.unsafeEntry("chapters/a\u{FFFD}.md")) { try TestZip.write(entries + [TestZipEntry(name: "chapters/a\u{07}.md", data: Data("x".utf8))]) }
    try expectRefusal(.unsafeEntry("chapters/\u{FFFD}dm.md")) { try TestZip.write(entries + [TestZipEntry(name: "chapters/\u{202E}dm.md", data: Data("x".utf8))]) }
    try expectRefusal(.unreadable("an entry name is listed twice")) {
      try TestZip.write(
        entries + [
          TestZipEntry(name: "images/cafe\u{301}.png", data: FixtureImages.png), TestZipEntry(name: "images/caf\u{E9}.png", data: FixtureImages.png),
        ])
    }
    let long = "../" + String(repeating: "a", count: 200)
    try expectRefusal(.unsafeEntry(String(long.prefix(64)) + "…")) { try TestZip.write(entries + [TestZipEntry(name: long, data: Data("x".utf8))]) }
  }

  @Test func shouldRefuseTextLongerThanALibraryKeeps() throws {
    try expectRefusal(.textTooLong(.title)) { try NovelFixture().with { $0.title = String(repeating: "T", count: 1_001) }.data() }
    try expectRefusal(.textTooLong(.chapterTitle(number: 2))) { try NovelFixture().with { $0.chapters[1].title = String(repeating: "c", count: 1_001) }.data() }
    try expectRefusal(.textTooLong(.tag)) { try NovelFixture().with { $0.tags = [String(repeating: "t", count: 101)] }.data() }
    try expectRefusal(.tooLarge(.tags)) { try NovelFixture().with { $0.tags = (0...64).map { "tag \($0)" } }.data() }
  }

  @Test func shouldTellEachSupportedImageTypeByItsBytes() {
    let webp = Data(Array("RIFF".utf8) + [0x1A, 0, 0, 0] + Array("WEBPVP8 ".utf8))
    let heic = Data([0, 0, 0, 0x18] + Array("ftypheic".utf8) + [0, 0, 0, 0])
    let avif = Data([0, 0, 0, 0x18] + Array("ftypavif".utf8) + [0, 0, 0, 0])
    #expect(BookImageType(sniffing: FixtureImages.png) == .png)
    #expect(BookImageType(sniffing: FixtureImages.jpeg) == .jpeg)
    #expect(BookImageType(sniffing: FixtureImages.gif) == .gif)
    #expect(BookImageType(sniffing: webp) == .webp)
    #expect(BookImageType(sniffing: heic) == .heic)
    #expect(BookImageType(sniffing: avif) == nil)
    #expect(BookImageType(sniffing: FixtureImages.text) == nil)
  }

  @Test func shouldLoadAFileFromDiskOffTheCallersActor() async throws {
    let directory = try ReaderStoreFixture.temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appending(path: "salt.shadownovel")
    try NovelFixture().data().write(to: url)
    let package = try await NovelFileReader.load(contentsOf: url)
    #expect(package.chapters.count == 2)
    await #expect(throws: ReaderImportError.notAReadingCopy) { try await NovelFileReader.load(contentsOf: directory.appending(path: "missing.shadownovel")) }
  }

  @Test func shouldTreatLineAndParagraphSeparatorsInNamesAsUnsafe() throws {
    let entries = try NovelFixture().entries()
    for separator in ["\u{2028}", "\u{2029}"] {
      try expectRefusal(.unsafeEntry("chapters/a\u{FFFD}.md")) { try TestZip.write(entries + [TestZipEntry(name: "chapters/a\(separator).md", data: Data("x".utf8))]) }
    }
  }
}
