import Foundation
import ShadowCore
import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("ExportSidecar blocks", TestTimeLimit.quick)
struct SidecarBlocksTests {
  private static func item(_ blocks: [BlockBranch]?) -> ExportSidecar.Item {
    let page = PageRecord(id: PageID(derivedID("test.folio.export", "page")), createdAt: 1, title: "Page", place: PagePlace(.workspace, rank: .first))
    return ExportSidecar.Item(page, path: "Page.md", digest: "0", blocks: blocks)
  }

  @Test func shouldKeepAnyBlocksAsTheyAre() throws {
    try forAll(iterations: 60) { generator in
      var trees = RandomTrees(generator, .html)
      let sidecar = ExportSidecar(items: [Self.item(trees.branches())])
      let read = ExportSidecar(sidecar.encoded())
      if read != sidecar { throw CocoaError(.fileReadCorruptFile) }
    }
  }

  @Test func shouldTellNoBlocksFromAPageWithoutAny() {
    #expect(ExportSidecar(ExportSidecar(items: [Self.item(nil)]).encoded())?.items.first?.blocks == nil)
    #expect(ExportSidecar(ExportSidecar(items: [Self.item([])]).encoded())?.items.first?.blocks == [])
  }

  /// Exports made before there were blocks in the record, and those of a version that writes them another way, are read without them.
  @Test func shouldReadTheRestWhereTheBlocksCannotBeRead() throws {
    let text = String(decoding: ExportSidecar(items: [Self.item([BlockBranch(.text(.paragraph, "Words"))])]).encoded(), as: UTF8.self)
    for (found, other) in [("\"blocks\":{", "\"others\":{"), ("com.shadow.apps.folio.blocks", "com.shadow.apps.folio.other")] {
      #expect(text.contains(found))
      let read = try #require(ExportSidecar(Data(text.replacing(found, with: other).utf8)))
      #expect(read.items == [Self.item(nil)])
    }
  }
}
