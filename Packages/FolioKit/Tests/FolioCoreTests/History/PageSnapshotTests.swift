import Foundation
import ShadowCore
import ShadowSync
import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("PageSnapshot", TestTimeLimit.standard)
struct PageSnapshotTests {
  private static func reread(_ snapshot: PageSnapshot) throws -> PageSnapshot {
    let json = CanonicalJSON.encode(snapshot.stored)
    return try PageSnapshot(stored: try CanonicalJSON.decode(json), of: .new(), page: snapshot.blocks.page)
  }

  @Test func shouldReadBackEveryPageOfABundle() throws {
    let desk = try TestDesk()
    for content in ContentBundleTests.sample(desk.workspace.moment()).pages.values {
      let snapshot = PageSnapshot(content)
      let read = try Self.reread(snapshot)
      #expect(read == snapshot)
      #expect(read.digest == snapshot.digest)
    }
  }

  @Test func shouldReadBackAnyTreeWhateverItsRanks() throws {
    try forAll { (generator: inout SeededGenerator) in
      let page = PageRecord(id: .new(), createdAt: 1, title: "Any", place: PagePlace(.workspace, rank: .first))
      var tree = BlockTree(page.id)
      for _ in 0..<20 { BlockTreeTests.randomEdit(&tree, using: &generator) }
      let snapshot = PageSnapshot(PageContent(page, blocks: tree))
      let read = try Self.reread(snapshot)
      #expect(read == snapshot)
      let reranked = PageSnapshot(PageContent(page, blocks: BlockTree(page.id, tree.branches)))
      #expect(reranked.digest == snapshot.digest)
      var edited = tree
      BlockTreeTests.randomEdit(&edited, using: &generator)
      let isSame = edited.branches == tree.branches
      #expect((PageSnapshot(PageContent(page, blocks: edited)).digest == snapshot.digest) == isSame)
    }
  }

  @Test func shouldKeepTheOrderADamagedTreeWasShownIn() throws {
    let page = PageRecord(id: .new(), createdAt: 1, place: PagePlace(.workspace, rank: .first))
    let ids = (0..<4).map { _ in BlockID.new() }.sorted()
    let ranks = try #require(Rank.between(nil, nil, count: 4))
    let records = ids.enumerated().map { index, id in
      BlockRecord(id: id, place: BlockPlace(page: page.id, parent: index < 2 ? .new() : nil, rank: ranks[index]), type: .known(.paragraph), text: BlockText(RichText("\(index)")))
    }
    let tree = BlockTree(records: records, of: page.id)
    #expect(tree.ordered == [ids[2], ids[3], ids[0], ids[1]])
    let snapshot = PageSnapshot(PageContent(page, blocks: tree))
    #expect(try Self.reread(snapshot).blocks.ordered == tree.ordered)
  }

  @Test func shouldCarryWhatThisBuildDoesNotKnow() throws {
    let blob = BlobID.random()
    let page = PageID.new()
    let block = BlockID.new()
    var attributes = BlockAttributes()
    attributes.members = ["poster": .object(["blob": blob.stored]), "tilt": 3]
    let tree = BlockTree(page, [BlockBranch(Block(id: block, type: .unknown("hologram"), text: "words", attributes: attributes, isChecked: true))])
    let snapshot = PageSnapshot(PageContent(PageRecord(id: page, createdAt: 1, place: PagePlace(.workspace, rank: .first)), blocks: tree))
    let read = try Self.reread(snapshot)
    #expect(read.blocks[block] == tree[block])
    #expect(snapshot.blobs == [blob])
  }

  @Test func shouldListEveryFileOnce() throws {
    func file(_ name: String) -> FileReference { FileReference(blob: .random(), name: name, type: "public.png", bytes: 10) }
    let (cover, picture, cell) = (file("cover"), file("picture"), file("cell"))
    let icon = BlobID.random()
    var attributes = BlockAttributes()
    attributes.file = picture
    var callout = BlockAttributes()
    callout.icon = .image(icon)
    let page = PageRecord(id: .new(), createdAt: 1, icon: .image(icon), cover: .image(cover, offset: 500), place: PagePlace(.database(.new()), rank: .first))
    let blocks = BlockTree(page.id, [Block(.image, attributes: attributes), Block(.callout, attributes: callout), Block(.image, attributes: attributes)].map { BlockBranch($0) })
    let snapshot = PageSnapshot(PageContent(page, blocks: blocks, cells: [.new(): .files([cell, cover])]))
    #expect(snapshot.files.map(\.blob) == [cover.blob, picture.blob, cell.blob, icon])
    #expect(snapshot.blobs == [cover.blob, picture.blob, cell.blob, icon].sorted())
  }

  @Test func shouldReadWhatItCanOfADamagedBody() throws {
    let (good, page) = (BlockID.new(), PageID.new())
    let json: JSONValue = [
      "format": 1, "title": 7, "icon": ["what": 1], "tags": ["nothing"], "later": true,
      "blocks": [
        ["id": good.stored, "type": "paragraph", "rank": "??", "text": ["fine ", ["t": "odd", "p": 3], 9]], ["id": "no id", "type": "paragraph"], ["id": BlockID.new().stored], 4,
      ],
      "cells": ["nothing": 1], "database": ["properties": [["name": "no id"]], "views": 3],
    ]
    let read = try PageSnapshot(stored: json, of: .new(), page: page)
    #expect(read.title.isEmpty && read.icon == .unsupported(["what": 1]) && read.tags.isEmpty && read.cells == [:] && read.database == DatabaseContent())
    #expect(read.blocks.ordered == [good] && read.blocks[good]?.text.plain == "fine odd")
    #expect(read.skippedBlocks == 3)
  }

  @Test func shouldRefuseWhatIsNoSnapshotOrANewerOne() {
    let id = VersionID.new()
    #expect(throws: FolioError.versionUnreadable(id)) { try PageSnapshot(stored: ["title": "x"], of: id, page: .new()) }
    #expect(throws: FolioError.versionUnreadable(id)) { try PageSnapshot(stored: 3, of: id, page: .new()) }
    #expect(throws: FolioError.versionNewer(id, format: 2)) { try PageSnapshot(stored: ["format": 2], of: id, page: .new()) }
  }

  /// What versions in people's workspaces are written as: this text changes only with `PageSnapshot.format`, and then the old one stays beside it.
  @Test func shouldReadAndWriteTheFirstFormat() throws {
    let text = """
      {"blocks":[{"id":"01890a5d-ac96-774b-bcce-b302099a8057","rank":"a0","text":["Read ",{"m":"b","t":"this"}],"type":"toggle"},\
      {"attributes":{"tilt":3},"checked":true,"id":"01890a5d-ac96-774b-bcce-b302099a8058","parent":"01890a5d-ac96-774b-bcce-b302099a8057","rank":"a0","text":["first"],"type":"todo"}],\
      "cells":{"01890a5d-ac96-774b-bcce-b302099a8059":{"checkbox":true}},"cover":{"color":"blue"},"format":1,"icon":{"emoji":"🗒"},"summary":"About",\
      "tags":["01890a5d-ac96-774b-bcce-b302099a805a"],"title":"Plan","variant":"page"}
      """
    let read = try PageSnapshot(stored: try CanonicalJSON.decode(Data(text.utf8), mode: .lenient), of: .new(), page: .new())
    #expect(read.title == "Plan" && read.icon == .emoji("🗒") && read.cover == .color(.blue) && read.summary == "About" && read.tags.count == 1 && read.skippedBlocks == 0)
    #expect(read.cells?.values.map { $0 } == [.checkbox(true)])
    #expect(read.blocks.branches.first?.children.first?.block.text == "first")
    #expect(String(decoding: CanonicalJSON.encode(read.stored), as: UTF8.self) == text)
  }

  @Test func shouldReadTheFirstPackedForm() throws {
    let packed = try #require(Data(base64Encoded: "AQAAAAAAAADLq1ZKyy/KTSxRsjLUUSrJLMlJVbJSKs5LLCjOyC9RGEIMpVoA"))
    let json = try #require(SnapshotCodec.unpack(packed))
    #expect(String(decoding: json, as: UTF8.self) == "{\"format\":1,\"title\":\"\(String(repeating: "snapshot ", count: 20))\"}")
  }

  @Test func shouldPackAndUnpackABody() {
    let long = Data(String(repeating: "{\"type\":\"paragraph\"}", count: 5_000).utf8)
    let packed = SnapshotCodec.pack(long)
    #expect(packed.count < long.count / 10)
    #expect(SnapshotCodec.unpack(packed) == long)
    let short = Data("{}".utf8)
    #expect(SnapshotCodec.unpack(SnapshotCodec.pack(short)) == short)
    #expect(SnapshotCodec.unpack(packed.prefix(packed.count / 2)) == nil)
    #expect(SnapshotCodec.unpack(packed.prefix(5)) == nil)
    #expect(SnapshotCodec.unpack(Data([1] + [UInt8](repeating: 255, count: 40))) == nil)
  }
}
