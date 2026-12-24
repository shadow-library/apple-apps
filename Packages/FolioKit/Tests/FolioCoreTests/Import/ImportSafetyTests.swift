import Foundation
import ShadowCore
import ShadowTestSupport
import Testing

@testable import FolioCore

/// Files made to do harm, or broken on their way.
@Suite("Import of hostile files", TestTimeLimit.standard)
struct ImportSafetyTests {
  private static func place(_ zip: HostileZip, _ desk: ImportDesk, as name: String = "Odd.zip") throws -> URL {
    let url = desk.folder.url.appending(path: name)
    try zip.data.write(to: url)
    return url
  }

  @Test func shouldNotLeaveTheArchive() async throws {
    var zip = HostileZip()
    zip.add("Words ![](../secret.png) [out](/etc/passwd) [up](../../Good.md)", as: "Good.md")
    zip.add("up", as: "../up.md")
    zip.add("up", as: "a/../../up.md")
    zip.add("root", as: "/etc/passwd.md")
    zip.add("drive", as: "C:\\windows\\x.md")
    zip.add("/etc/passwd", as: "link.md", isLink: true)
    zip.add("inside", as: "Folder/../Inside.md")
    let desk = try ImportDesk()
    let found = try await desk.bring(try Self.place(zip, desk))
    #expect(!found.outline.contains { $0.contains("up") || $0.contains("passwd") || $0.contains("link") })
    #expect(found.outline.contains("Good"))
    #expect(found.warnings(.unsafePath).count >= 4)
    #expect(found.warnings(.attachmentMissing).count == 1)
    #expect(found.lines(try found.page("Good")).first?.contains("etc") == false)
    #expect(try FileManager.default.contentsOfDirectory(atPath: desk.folder.url.path(percentEncoded: false)) == ["Odd.zip"])
  }

  @Test func shouldNotFollowLinksOutOfAFolder() async throws {
    let desk = try ImportDesk()
    let outside = try desk.place(["Secret.md": "secret", "secret.png": "x"], in: "Outside")
    let inside = try desk.place(["A.md": "a ![](Way/secret.png)", "B/C.md": "c"], in: "Inside")
    let manager = FileManager.default
    try manager.createSymbolicLink(at: inside.appending(path: "Way"), withDestinationURL: outside)
    try manager.createSymbolicLink(at: inside.appending(path: "File.md"), withDestinationURL: outside.appending(path: "Secret.md"))
    // A way back to the folder itself has no end.
    try manager.createSymbolicLink(at: inside.appending(path: "B/Round"), withDestinationURL: inside)
    let found = try await desk.bring(inside)
    #expect(found.outline == ["A", "/B", "  C"])
    #expect(found.warnings(.unsafePath).map(\.file).sorted() == ["B/Round", "File.md", "Way"])
    #expect(found.warnings(.attachmentMissing).count == 1)
  }

  @Test func shouldKeepToItsLimits() async throws {
    let desk = try ImportDesk()
    let files = Dictionary(uniqueKeysWithValues: (0..<30).map { ("F/\($0).md", String(repeating: "word ", count: 200)) })
    let zip = try desk.zip(files, as: "Many.zip")
    let folder = try desk.place(files, in: "Many")
    func refuses(_ change: (inout ImportLimits) -> Void) async throws {
      var options = ImportOptions()
      change(&options.limits)
      for url in [zip, folder] {
        await #expect(performing: { _ = try await desk.importer.plan([url], options: options) }, throws: { ($0 as? FolioError)?.reason == .importTooLarge })
      }
    }
    try await refuses { $0.files = 29 }
    try await refuses { $0.pages = 29 }
    try await refuses { $0.bytes = 29_000 }
    try await refuses { $0.textBytes = 29_000 }
    #expect(try await desk.importer.plan([zip]).counts.pages == 30)

    var options = ImportOptions()
    options.limits.attachmentBytes = 10
    options.limits.markup.bytes = 1_000
    let some = try desk.place(
      ["A.md": "a ![](big.png) ![](small.png)", "big.png": String(repeating: "x", count: 11), "small.png": "x", "Long.md": files["F/0.md"] ?? "" + "more"], in: "Some")
    let found = try await desk.bring(some, options: options)
    #expect(found.warnings(.attachmentTooLarge).map(\.file) == ["big.png"])
    #expect(found.outline.first == "A")
    #expect(found.lines(try found.page("A")).contains("image <small.png>"))
  }

  /// The sizes an archive gives are only its word.
  @Test func shouldNotBelieveAnArchive() async throws {
    let desk = try ImportDesk()
    var small = HostileZip()
    small.add(String(repeating: "a", count: 100_000), as: "A.md", claiming: 10)
    small.add("fine", as: "B.md")
    var large = HostileZip()
    large.add("a", as: "A.md", claiming: 4_000_000_000)
    large.add("fine", as: "B.md")
    for (index, zip) in [small, large].enumerated() {
      let url = try Self.place(zip, desk, as: "\(index).zip")
      let error = await #expect(throws: FolioError.self) {
        let found = try await desk.bring(url)
        #expect(found.outline.contains("B"))
        #expect(found.warnings(.unreadableFile).count + found.warnings(.fileTooLarge).count == 1)
        throw FolioError(.importUnreadable, "told")
      }
      #expect([.importUnreadable, .importTooLarge].contains(error?.reason))
    }
  }

  @Test func shouldSkipWhatIsDamaged() async throws {
    let desk = try ImportDesk()
    var zip = HostileZip()
    zip.add("Fine ![](pic.png)", as: "Good.md")
    zip.add("Broken words", as: "Bad.md", isDamaged: true)
    zip.add("picture", as: "pic.png", isDamaged: true)
    let found = try await desk.bring(try Self.place(zip, desk))
    #expect(found.warnings.contains("unreadable_file Bad.md"))
    #expect(found.outline.contains("Good"))
    #expect(found.outcome.missing.map(\.name) == ["pic.png"])
    for (name, data) in [("cut.zip", zip.data.dropLast(30)), ("empty.zip", Data()), ("words.zip", Data("PK\u{3}\u{4} nothing".utf8))] {
      let url = desk.folder.url.appending(path: name)
      try Data(data).write(to: url)
      await #expect(performing: { _ = try await desk.importer.plan([url]) }, throws: { ($0 as? FolioError)?.reason == .importUnreadable })
    }
    await #expect(performing: { _ = try await desk.importer.plan([desk.folder.url.appending(path: "not there.md")]) }, throws: { $0 is FolioError })
  }

  /// Only an archive of nothing but archives is an export in parts; any other archive in it is a file like all others.
  @Test func shouldNotGoOnUnpacking() async throws {
    let desk = try ImportDesk()
    var data = Data("deep".utf8)
    var name = "Deep.md"
    for level in 0..<6 {
      let url = try desk.zip([name: data, "Page \(level).md": Data("level \(level)".utf8)], as: "level.zip")
      data = try Data(contentsOf: url)
      name = "Part-\(level + 1).zip"
    }
    let url = desk.folder.url.appending(path: "Outer.zip")
    try data.write(to: url)
    let found = try await desk.bring(url)
    #expect(found.outline == ["Files", "Page 5"])
    #expect(found.lines(try found.page("Files")) == ["file <Part-5.zip>"])
    #expect(try Self.leftovers(of: desk) == 0)
  }

  @Test func shouldLeaveOutWhatIsTooDeep() async throws {
    let desk = try ImportDesk()
    let deep = (0..<40).map { "d\($0)" }.joined(separator: "/")
    for url in [try desk.zip(["A.md": "a", deep + "/B.md": "b"], as: "Deep.zip"), try desk.place(["A.md": "a", deep + "/B.md": "b"], in: "Deep")] {
      let found = try await desk.bring(url)
      #expect(found.outline.contains("A"))
      #expect(!found.warnings(.tooDeep).isEmpty)
      #expect(!found.outline.contains { $0.hasSuffix(" B") })
    }
  }

  /// Folders are nested no deeper than the disk allows, but a record can say that anything is in anything, and in itself.
  @Test func shouldBearPagesInPagesWithoutEnd() async throws {
    let desk = try ImportDesk()
    let ids = (0..<600).map { _ in PageID(UUID()) }
    let deep = CanonicalJSON.encode(
      .object([
        "format": .string(BlockClipboard.format), "version": .int(1),
        "blocks": .array((0..<3_000).map { .object(["id": .string(UUID().uuidString.lowercased()), "type": "paragraph", "depth": .int($0), "text": .string("x")]) }),
      ]))
    let blocks = try BlockClipboard.branches(in: deep)
    let text = Data("text".utf8)
    let items = ids.enumerated().map { index, id in
      // The last hundred are a ring.
      let parent = index == 500 ? 599 : index - 1
      let place = PagePlace(parent < 0 ? .workspace : .page(ids[parent]), rank: .first)
      return ExportSidecar.Item(
        PageRecord(id: id, createdAt: 1, title: "\(index)", place: place), path: "\(index).md", digest: index == 0 ? sha256Hex(text) : nil, blocks: index == 0 ? blocks : nil)
    }
    var files = Dictionary(uniqueKeysWithValues: ids.indices.map { ("\($0).md", text) })
    files["folio.json"] = ExportSidecar(roots: [ids[0]], items: items).encoded()
    let found = try await desk.bring(try desk.zip(files, as: "Chain.zip"))
    #expect(found.bundle.pages.count == 600)
    #expect(found.plan.outline.count == 2)
    #expect(found.warnings(.movedUp).count == 399)
    #expect(try found.page("0").blocks.placed.count == 3_000)
  }

  @Test func shouldNeverAskTheNetwork() async throws {
    let desk = try ImportDesk()
    let found = try await desk.bring(
      try desk.place(
        [
          "A.md": "![pic](https://example.com/a.png) and [site](https://example.com) and [bad](javascript:alert(1)) and ![file](file:///etc/passwd)",
          "B.html":
            "<h1>B</h1><img src='http://example.com/b.png' alt='b'><script src='http://example.com/x.js'></script><a href='javascript:x()'>run</a><iframe src='https://example.com/v'></iframe>",
        ], in: "Web"))
    #expect(found.warnings(.remotePicture).map(\.file).sorted() == ["A.md", "B.html"])
    let text = found.bundle.pages.values.flatMap { found.lines($0) }.joined(separator: "\n")
    #expect(!text.contains("javascript:"))
    #expect(!text.contains("file:"))
    #expect(found.warnings.contains("attachment_missing A.md | file:///etc/passwd"))
    #expect(text.contains("[pic|https://example.com/a.png]"))
    #expect(found.bundle.pages.values.allSatisfy { !$0.blocks.placed.values.contains { $0.block.type == .image } })
  }

  @Test func shouldBearOddNumbers() async throws {
    let desk = try ImportDesk()
    let cover = { (offset: String) in
      "<html><body><article class=\"page sans\"><header><img class=\"page-cover-image\" src=\"c.png\" style=\"object-position:center \(offset)%\"/>"
        + "<h1 class=\"page-title\">\(offset.prefix(4))</h1></header><div class=\"page-body\"></div></article></body></html>"
    }
    let picture = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    let huge = String(repeating: "9", count: 500)
    let files = ["a.html": Data(cover(huge).utf8), "b.html": Data(cover("1234567890123456789012345").utf8), "c.html": Data(cover("-5").utf8), "c.png": picture]
    let found = try await desk.bring(try desk.place(files, in: "Odd"))
    let offsets = found.bundle.pages.values.compactMap { content -> Int? in if case .image(_, let offset) = content.page.cover { offset } else { nil } }
    #expect(offsets.sorted() == [500, 1000, 1000])
  }

  /// Whatever the bytes are, the result is pages or an error, never a crash, and the store stays whole.
  @Test func shouldBearAnyBytes() async throws {
    let desk = try ImportDesk()
    let seeds = try ImportDesk.files(of: "notion-markdown").merging(try ImportDesk.files(of: "folio")) { $1 }.sorted { $0.key < $1.key }
    var generator = SeededGenerator(seed: 11)
    for round in 0..<25 {
      var files = [String: Data]()
      for (path, data) in seeds where generator.chance(0.7) {
        var bytes = [UInt8](data)
        for _ in 0..<generator.int(in: 0...6) where !bytes.isEmpty {
          let at = generator.int(in: 0...bytes.count - 1)
          switch generator.int(in: 0...2) {
          case 0: bytes[at] = UInt8(generator.int(in: 0...255))
          case 1: bytes.removeSubrange(at..<min(bytes.count, at + generator.int(in: 1...40)))
          default: bytes.insert(contentsOf: bytes[at..<min(bytes.count, at + 30)], at: generator.int(in: 0...bytes.count))
          }
        }
        files[path] = Data(bytes)
      }
      guard !files.isEmpty else { continue }
      let url = try desk.zip(files, as: "\(round).zip")
      let found = try await desk.bring(url)
      for page in found.bundle.pages.values { _ = found.lines(page) }
      var archive = [UInt8](try Data(contentsOf: url))
      for _ in 0..<4 { archive[generator.int(in: 0...archive.count - 1)] ^= UInt8(generator.int(in: 1...255)) }
      let broken = desk.folder.url.appending(path: "broken.zip")
      try Data(archive).write(to: broken)
      do { _ = try await desk.bring(broken) } catch let error as FolioError { #expect([.importUnreadable, .importTooLarge, .importOutdated].contains(error.reason), "\(error)") }
    }
  }

  /// The folders with unpacked archives that this desk's imports left.
  private static func leftovers(of desk: ImportDesk) throws -> Int {
    let prefix = "\(ImportScratch.prefix)\(desk.desk.workspace.moment().device)"
    return try FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path(percentEncoded: false)).count { $0.hasPrefix(prefix) }
  }
}
