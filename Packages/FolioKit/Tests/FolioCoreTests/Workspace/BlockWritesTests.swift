import Foundation
import GRDB
import ShadowCore
import ShadowStore
import Testing

@testable import FolioCore

@Suite("BlockWrites", TestTimeLimit.standard)
struct BlockWritesTests {
  private static func pair() async throws -> (TestDesk, TestDesk, PageID, BlockID) {
    let (desk, other) = (try TestDesk(), try TestDesk(seed: 2))
    let block = Block(.paragraph, "start")
    let page = try await desk.addPage("Shared", [BlockBranch(block)])
    try await desk.send(to: other)
    return (desk, other, page, block.id)
  }

  @Test func shouldWriteOnlyWhatChanged() async throws {
    let (desk, _, page, block) = try await Self.pair()
    let before = try await desk.workspace.store.pendingChanges(limit: .max).count
    try await desk.edit(page) { tree in tree.update(block) { $0.isChecked = true } }
    let lines = try await desk.workspace.store.pendingChanges(limit: .max).dropFirst(before)
    #expect(lines.count == 1)
    #expect(String(decoding: try #require(lines.first).line, as: UTF8.self).contains("\"fields\":{\"checked\":true}"))
  }

  @Test func shouldMergeATypeChangeWithTyping() async throws {
    let (desk, other, page, block) = try await Self.pair()
    try await desk.edit(page) { tree in tree.update(block) { $0.type = .known(.heading1) } }
    try await other.edit(page) { tree in tree.update(block) { $0.text = "typed" } }
    try await desk.exchange(with: other)
    for device in [desk, other] {
      let merged = try await device.blocks(of: page)[block]
      #expect(merged?.type.known == .heading1 && merged?.text == "typed")
    }
  }

  @Test func shouldNoteTheTextAnotherDeviceReplacedWithoutSeeingIt() async throws {
    let (desk, other, page, block) = try await Self.pair()
    try await desk.edit(page) { tree in tree.update(block) { $0.text = "first" } }
    other.advance(by: 10)
    try await other.edit(page) { tree in tree.update(block) { $0.text = "second" } }
    try await desk.exchange(with: other)
    #expect(try await desk.blocks(of: page)[block]?.text == "second")
    let lost = try await desk.workspace.store.read { transaction in try String.fetchAll(transaction.database, sql: "SELECT text FROM \(LostTextTable.name)") }
    #expect(lost == ["[\"first\"]"])
    let none = try await other.workspace.store.read { transaction in try transaction.database.tableExists(LostTextTable.name) }
    #expect(!none, "the device whose text won lost nothing")
  }

  @Test func shouldNoteNothingWhenTheNewerTextHadSeenTheOlder() async throws {
    let (desk, other, page, block) = try await Self.pair()
    try await desk.edit(page) { tree in tree.update(block) { $0.text = "first" } }
    try await desk.exchange(with: other)
    other.advance(by: 10)
    try await other.edit(page) { tree in tree.update(block) { $0.text = "second" } }
    try await other.edit(page) { tree in tree.update(block) { $0.text = "third" } }
    try await desk.exchange(with: other)
    #expect(try await !desk.workspace.store.read { transaction in try transaction.database.tableExists(LostTextTable.name) })
  }

  @Test func shouldKeepATextThatArrivedWhileTheBlockWasBeingTyped() async throws {
    let (desk, other, page, block) = try await Self.pair()
    let base = try await desk.blocks(of: page)
    var edited = base
    edited.update(block) { $0.text = "typing here" }
    other.advance(by: 1)
    try await other.edit(page) { tree in tree.update(block) { $0.text = "arrived" } }
    try await other.send(to: desk)
    let stored = try await desk.blocks(of: page)
    let rebased = edited.rebased(from: base, onto: stored)
    #expect(rebased[block]?.text == "typing here")
    try await desk.workspace.write { moment, transaction in _ = try BlockWrites.commit(rebased, from: stored, at: moment, in: &transaction) }
    let kept = try await desk.workspace.read { try $0.conflicts(on: page) }
    #expect(kept.map(\.text) == ["arrived"])
  }

  @Test func shouldBringBackARemovedBlock() async throws {
    let (desk, _, page, block) = try await Self.pair()
    let before = try await desk.blocks(of: page)
    try await desk.edit(page) { tree in tree.remove(block) }
    #expect(try await desk.blocks(of: page).isEmpty)
    let removed = try await desk.blocks(of: page)
    try await desk.workspace.write { moment, transaction in _ = try BlockWrites.commit(before, from: removed, at: moment, in: &transaction) }
    #expect(try await desk.blocks(of: page) == before)
    #expect(try await desk.workspace.read { try $0.conflicts(on: page) }.isEmpty)
  }

  @Test func shouldKeepLiveBlocksWhenAnUnreadableOneIsEdited() async throws {
    let (desk, _, page, block) = try await Self.pair()
    try await desk.workspace.store.write { transaction in _ = try transaction.set(block.ref, ["type": "hologram"]) }
    let tree = try await desk.blocks(of: page)
    #expect(tree[block]?.type == .unknown("hologram"))
    try await desk.edit(page) { tree in tree.insert([BlockBranch(Block(.divider))], at: BlockPosition(index: 0)) }
    #expect(try await desk.blocks(of: page)[block]?.type == .unknown("hologram"))
  }

  @Test func shouldSayWhichTextWasSeenWhenABlockIsRemoved() async throws {
    let (desk, _, page, block) = try await Self.pair()
    let version = try #require(try await desk.blocks(of: page).versions[block])
    try await desk.edit(page) { tree in tree.remove(block) }
    let state = try await desk.workspace.store.read { transaction in try transaction.state(of: block.ref) }
    guard case .record(let record) = state else {
      Issue.record("the block is not there any more")
      return
    }
    #expect(record[field: CommonField.removed.rawValue]?.value == ["seen": version.stored])
    #expect(BlockRecord.reading(state, of: block.ref).entry?.isRemoved == true)
  }
}
