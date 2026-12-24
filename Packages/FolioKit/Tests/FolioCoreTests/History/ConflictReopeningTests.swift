import Testing

@testable import FolioCore

@Suite("Reopened conflicts", TestTimeLimit.standard)
struct ConflictReopeningTests {
  /// Two devices whose first block says "theirs" while "mine" is kept, or is gone while "mine" is kept.
  private static func desks(removing: Bool) async throws -> (desks: [TestDesk], page: PageID, item: ConflictItem) {
    let desks = [try TestDesk(seed: 1), try TestDesk(seed: 2)]
    let block = Block(.paragraph, "start")
    let page = try await desks[0].addPage("Shared", [BlockBranch(block), BlockBranch(Block(.paragraph, "last"))])
    try await sync(desks)
    try await desks[0].edit(page) { tree in tree.update(block.id) { $0.text = "mine" } }
    desks[1].advance(by: 10)
    try await desks[1].edit(page) { tree in if removing { tree.remove(block.id) } else { tree.update(block.id) { $0.text = "theirs" } } }
    try await sync(desks)
    return (desks, page, try #require(try await conflicts(on: desks[0]).first))
  }

  private static func sync(_ desks: [TestDesk]) async throws {
    for _ in 0..<3 {
      try await desks[0].exchange(with: desks[1])
      for desk in desks { try await ConflictKeeper(desk.workspace).keep() }
    }
  }

  private static func conflicts(on desk: TestDesk) async throws -> [ConflictItem] { try await desk.workspace.read { try ConflictList.load(in: $0) }.items }

  private static func texts(_ page: PageID, on desk: TestDesk) async throws -> [String] {
    let tree = try await desk.blocks(of: page)
    return tree.ordered.compactMap { tree[$0]?.text.plain }
  }

  @Test(arguments: [ConflictChoice.keepCurrent, .useKept], [false, true])
  func shouldAskAgainAsBefore(_ choice: ConflictChoice, _ removing: Bool) async throws {
    let (desks, page, item) = try await Self.desks(removing: removing)
    let writes = ConflictWrites(desks[0].workspace)
    let before = try await Self.texts(page, on: desks[0])
    #expect(item.canReopen(after: choice) && !item.canReopen(after: .keepBoth))
    #expect(try await writes.reopen([item]) == 0, "one that still asks is left alone")
    for _ in 0..<2 {
      #expect(try await writes.resolve([item.id], choice) == 1)
      try await Self.sync(desks)
      desks[0].advance(by: 5)
      #expect(try await writes.reopen([item]) == 1)
      desks[0].advance(by: 5)
      try await Self.sync(desks)
      for desk in desks {
        #expect(try await Self.texts(page, on: desk) == before)
        #expect(try await Self.conflicts(on: desk) == [item])
      }
    }
    try await writes.resolve([item.id], .useKept)
    try await Self.sync(desks)
    for desk in desks { #expect(try await Self.texts(page, on: desk) == ["mine", "last"]) }
  }

  @Test func shouldLeaveWhatWasTypedMeanwhile() async throws {
    let (desks, page, item) = try await Self.desks(removing: false)
    let writes = ConflictWrites(desks[0].workspace)
    try await writes.resolve([item.id], .useKept)
    try await desks[0].edit(page) { tree in tree.update(item.block) { $0.text = "mine and more" } }
    #expect(try await writes.reopen([item]) == 1)
    #expect(try await Self.texts(page, on: desks[0]) == ["mine and more", "last"])
    #expect(try await Self.conflicts(on: desks[0]).map(\.kept) == ["mine"])
  }

  @Test func shouldPassOverConflictsOfDeletedPages() async throws {
    let (desks, page, item) = try await Self.desks(removing: false)
    let writes = ConflictWrites(desks[0].workspace)
    try await writes.resolve([item.id], .keepCurrent)
    let pages = PageWrites(desks[0].workspace)
    _ = try await pages.trash([page])
    _ = try await pages.deleteForever([page])
    #expect(try await writes.reopen([item]) == 0)
  }
}
