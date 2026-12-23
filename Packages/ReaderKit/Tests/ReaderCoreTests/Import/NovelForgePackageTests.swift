import Foundation
import ShadowReading
import Testing

@testable import ReaderCore

/// A reading copy exactly as Novel Forge writes it, holding every kind of chapter content and picture; Novel Forge's own tests keep the file current.
@Suite("Novel Forge reading copy", TestTimeLimit.quick)
struct NovelForgePackageTests {
  private static func data() throws -> Data {
    var root = URL(fileURLWithPath: #filePath)
    while root.lastPathComponent != "Packages" { root.deleteLastPathComponent() }
    return try Data(contentsOf: root.appending(path: "NovelForgeKit/Fixtures/export/rich-novel.shadownovel"))
  }

  private static func imported(_ harness: ImportHarness) async throws -> ContentListing {
    let package = try NovelFileReader.read(try data())
    _ = try await harness.importer.apply(package, preview: try await harness.importer.preview(package))
    return try await harness.reads.listing(of: package.novel)
  }

  @Test func shouldImportEveryPictureWithItsKindNameAndCaption() async throws {
    try await ImportHarness.withStores { harness in
      let listing = try await Self.imported(harness)
      #expect(listing.gallery.map(\.kind) == [.known(.character), .known(.item), .known(.location), .known(.faction)])
      #expect(listing.gallery.map(\.name) == ["Mara Vell", "The Ember Ledger", "The Harbor Tower", "The Lantern Guild"])
      #expect(listing.gallery.map(\.firstChapter) == [1, 1, 2, 1])
      #expect(listing.gallery[2].description == "Ninety-one steps to the lamp.")
      #expect(listing.gallery[2].pictures.map(\.caption) == ["From the quay"])
      #expect(listing.images.count { $0.role == .known(.scene) } == 2)
      for image in listing.images { #expect(try await !harness.reads.data(of: image).isEmpty) }
    }
  }

  @Test func shouldReadEveryKindOfBlockAndFindThePlacedScene() async throws {
    try await ImportHarness.withStores { harness in
      let listing = try await Self.imported(harness)
      let book = try #require(listing.book)
      let first = try #require(listing.chapters.first)
      let markdown = try await harness.reads.markdown(of: first.record.chapter, in: book.novel).text
      let blocks = try MarkdownParser(localImageIDs: Set(listing.images.flatMap(\.references))).parse(markdown)
      let panels = blocks.compactMap { if case .panel(let panel) = $0 { panel.kind } else { nil } }
      #expect(panels == [.system, .letter, .chat, .note])
      #expect(blocks.contains { if case .table = $0 { true } else { false } })
      #expect(blocks.contains { if case .footnote = $0 { true } else { false } })
      let scene = try #require(blocks.flatMap(\.images).first)
      guard case .local(let id) = scene.source else {
        Issue.record("the placed scene was not found: \(scene.source)")
        return
      }
      #expect(scene.alt == "The gale over the quay")
      #expect(listing.images.first { $0.references.contains(id) }?.chapter == first.record.chapter)
    }
  }
}
