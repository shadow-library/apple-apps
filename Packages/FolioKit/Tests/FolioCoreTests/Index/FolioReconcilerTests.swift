import Foundation
import GRDB
import ShadowCore
import ShadowStore
import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("FolioReconciler", TestTimeLimit.property)
struct FolioReconcilerTests {
  /// Everything the index holds, the rows' own numbers left out.
  static func contents(in database: Database) throws -> [String: [String]] {
    var contents = [String: [String]]()
    for table in FolioKind.allCases.map(IndexTable.name(of:)) + [LinkTable.name, FaultTable.name, RemovedTable.name] {
      contents[table] = try Row.fetchAll(database, sql: "SELECT * FROM \(table)").map(\.description).sorted()
    }
    contents[TextTable.name] = try Row.fetchAll(database, sql: "SELECT source, field, page, text FROM \(TextTable.name)").map(\.description).sorted()
    return contents
  }

  static func expectEqualToRebuild(_ store: VaultStore) async throws {
    let (kept, rebuilt) = try await store.write { transaction in
      let kept = try contents(in: transaction.database)
      try FolioReconciler().rebuild(in: transaction.database)
      return (kept, try contents(in: transaction.database))
    }
    #expect(kept == rebuilt)
  }

  @Test func shouldKeepAnIndexEqualToOneBuiltFromScratch() async throws {
    let desk = try TestDesk()
    let other = try TestDesk(seed: 2)
    let link = try await desk.addPage("Target")
    let page = try await desk.addPage("Page", [BlockBranch(Block(.paragraph, RichText([InlineSpan("see "), InlineSpan("Target", InlineStyle(target: .page(link)))])))])
    try await desk.exchange(with: other)
    var generator = SeededGenerator(seed: 7)
    for round in 0..<12 {
      for (index, writer) in [desk, other].enumerated() {
        let seed = generator.next()
        try await writer.edit(page) { tree in
          var generator = SeededGenerator(seed: seed)
          for _ in 0..<3 { BlockTreeTests.randomEdit(&tree, using: &generator) }
        }
        if round == 4, index == 0 { try await writer.workspace.write { _, transaction in try PageRecord.edit(page, in: &transaction) { $0.title = "Renamed" } } }
      }
      try await desk.exchange(with: other)
    }
    try await Self.expectEqualToRebuild(desk.workspace.store)
    try await Self.expectEqualToRebuild(other.workspace.store)
    let trees = (try await desk.blocks(of: page), try await other.blocks(of: page))
    #expect(trees.0 == trees.1)
  }

  @Test func shouldKnowWhatWasRemovedFromAPageUntilItComesBack() async throws {
    let desk = try TestDesk()
    let block = Block(.paragraph, "words")
    let page = try await desk.addPage("Page", [BlockBranch(block)])
    let before = try await desk.blocks(of: page)
    func removed() async throws -> [String] {
      try await desk.workspace.read { reads in try reads.run { try String.fetchAll($0, sql: "SELECT kind || ' ' || key || ' ' || owner FROM \(RemovedTable.name)") } }
    }
    try await desk.edit(page) { $0.remove(block.id) }
    #expect(try await removed() == ["fo_block \(block.id.text) \(page.text)"])
    try await desk.workspace.write { moment, transaction in _ = try BlockWrites.commit(before, from: BlockTree(page), at: moment, in: &transaction) }
    #expect(try await removed().isEmpty)
  }

  @Test func shouldBuildTheIndexOfAStoreThatHasNone() async throws {
    let desk = try TestDesk()
    let page = try await desk.addPage("Kept", [BlockBranch(Block(.paragraph, "words"))])
    try await desk.workspace.store.write { transaction in
      try transaction.database.execute(sql: "UPDATE fo_index_layout SET fingerprint = 'old'")
      try transaction.database.execute(sql: "DELETE FROM grdb_migrations WHERE identifier LIKE ?", arguments: [FolioReconciler.migrationPrefix + "%"])
    }
    try desk.workspace.store.close()
    let vault = try #require(FolioVault(directory: desk.directory))
    let reopened = FolioWorkspace(try FolioStore.open(vault, wallClock: { desk.now }))
    #expect(try await reopened.read { try $0.page(page) }?.title == "Kept")
    #expect(try await reopened.read { try $0.blocks(of: page) }.count == 1)
  }

  @Test func shouldLeaveARecordItCannotReadOutAndCarryOn() async throws {
    let desk = try TestDesk()
    let page = try await desk.addPage("Page")
    let block = BlockID.new()
    try await desk.workspace.store.write { transaction in _ = try transaction.set(block.ref, ["type": "paragraph", "place": "nowhere"]) }
    #expect(try await desk.blocks(of: page).isEmpty)
    try await Self.expectEqualToRebuild(desk.workspace.store)
  }
}
