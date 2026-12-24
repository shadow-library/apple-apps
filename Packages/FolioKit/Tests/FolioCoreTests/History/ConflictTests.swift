import GRDB
import ShadowCore
import ShadowStore
import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("Conflicts", TestTimeLimit.standard)
struct ConflictTests {
  private static func desks(_ count: Int, _ text: RichText = "start") async throws -> (desks: [TestDesk], page: PageID, block: BlockID) {
    let desks = try (0..<count).map { try TestDesk(seed: UInt64($0 + 1)) }
    let block = Block(.paragraph, text)
    let page = try await desks[0].addPage("Shared", [BlockBranch(block), BlockBranch(Block(.paragraph, "last"))])
    try await sync(desks)
    return (desks, page, block.id)
  }

  /// Every device gets everything and keeps what was lost, until nothing is left to pass on.
  private static func sync(_ desks: [TestDesk]) async throws {
    for _ in 0..<3 {
      for desk in desks { for other in desks where other !== desk { try await desk.send(to: other) } }
      for desk in desks { try await ConflictKeeper(desk.workspace).keep() }
    }
  }

  private static func type(_ text: RichText, in block: BlockID, _ page: PageID, on desk: TestDesk) async throws {
    try await desk.edit(page) { tree in tree.update(block) { $0.text = text } }
  }

  private static func conflicts(on desk: TestDesk) async throws -> [ConflictItem] { try await desk.workspace.read { try ConflictList.load(in: $0) }.items }

  private static func texts(_ page: PageID, on desk: TestDesk) async throws -> [String] {
    let tree = try await desk.blocks(of: page)
    return tree.ordered.compactMap { tree[$0]?.text.plain }
  }

  /// All devices show the same page and the same conflicts, which are returned.
  @discardableResult
  private static func expectSame(_ desks: [TestDesk], _ page: PageID) async throws -> [ConflictItem] {
    let (first, tree) = (try await conflicts(on: desks[0]), try await desks[0].blocks(of: page))
    for desk in desks.dropFirst() {
      let (others, theirs) = (try await conflicts(on: desk), try await desk.blocks(of: page))
      #expect(others == first && theirs == tree)
    }
    return first
  }

  @Test func shouldKeepTheTextThatLost() async throws {
    let (desks, page, block) = try await Self.desks(2)
    try await Self.type("start here", in: block, page, on: desks[0])
    desks[1].advance(by: 10)
    try await Self.type("start there", in: block, page, on: desks[1])
    try await Self.sync(desks)
    let conflicts = try await Self.expectSame(desks, page)
    let conflict = try #require(conflicts.first)
    #expect(conflicts.count == 1 && conflict.kept == "start here" && conflict.current == "start there" && conflict.pageTitle == "Shared")
    #expect(TextDiffTests.line(conflict.diff) == "start [-here-]{+there+}")
    #expect(try await desks[0].workspace.read { try ConflictList.count(in: $0) } == 1)
    #expect(try await ConflictKeeper(desks[0].workspace).keep() == 0, "it is kept once")
    let noted = try await desks[0].workspace.store.read { transaction in try Int.fetchOne(transaction.database, sql: "SELECT COUNT(*) FROM \(LostTextTable.name)") }
    #expect(noted == 0)
  }

  @Test(arguments: ConflictChoice.allCases)
  func shouldSettleAConflictOnEveryDevice(_ choice: ConflictChoice) async throws {
    let (desks, page, block) = try await Self.desks(3)
    try await Self.type("mine", in: block, page, on: desks[0])
    desks[1].advance(by: 10)
    try await Self.type("theirs", in: block, page, on: desks[1])
    try await Self.sync(desks)
    let conflict = try #require(try await Self.expectSame(desks, page).first)
    desks[2].advance(by: 20)
    #expect(try await ConflictWrites(desks[2].workspace).resolve([conflict.id], choice) == 1)
    #expect(try await ConflictWrites(desks[2].workspace).resolve([conflict.id], choice) == 0)
    try await Self.sync(desks)
    #expect(try await Self.expectSame(desks, page).isEmpty)
    let expected =
      switch choice {
      case .keepCurrent: ["theirs", "last"]
      case .useKept: ["mine", "last"]
      case .keepBoth: ["theirs", "mine", "last"]
      }
    #expect(try await Self.texts(page, on: desks[0]) == expected)
  }

  @Test func shouldChangeNothingOnALockedPage() async throws {
    let (desks, page, block) = try await Self.desks(2)
    try await Self.type("mine", in: block, page, on: desks[0])
    desks[1].advance(by: 10)
    try await Self.type("theirs", in: block, page, on: desks[1])
    try await Self.sync(desks)
    let conflict = try #require(try await Self.expectSame(desks, page).first)
    try await desks[0].pages.setLocked(true, page)
    let writes = ConflictWrites(desks[0].workspace)
    for choice in [ConflictChoice.useKept, .keepBoth] {
      #expect(await reason { try await writes.resolve([conflict.id], choice) } == .pageLocked)
    }
    #expect(try await Self.texts(page, on: desks[0]) == ["theirs", "last"])
    #expect(try await Self.conflicts(on: desks[0]) == [conflict])
    #expect(try await writes.resolve([conflict.id], .keepCurrent) == 1, "leaving the page as it is asks nothing of it")
  }

  @Test(arguments: ConflictChoice.allCases, ConflictChoice.allCases)
  func shouldBearTwoDevicesSettlingAtOnce(_ first: ConflictChoice, _ second: ConflictChoice) async throws {
    let (desks, page, block) = try await Self.desks(2)
    try await Self.type("mine", in: block, page, on: desks[0])
    desks[1].advance(by: 10)
    try await Self.type("theirs", in: block, page, on: desks[1])
    try await Self.sync(desks)
    let conflict = try #require(try await Self.expectSame(desks, page).first)
    try await ConflictWrites(desks[0].workspace).resolve([conflict.id], first)
    desks[1].advance(by: 1)
    try await ConflictWrites(desks[1].workspace).resolve([conflict.id], second)
    try await Self.sync(desks)
    #expect(try await Self.expectSame(desks, page).isEmpty)
    let texts = try await Self.texts(page, on: desks[0])
    let choices = Set([first, second])
    #expect(texts.first == (choices.contains(.useKept) ? "mine" : "theirs"))
    #expect(texts.count == (choices.contains(.keepBoth) ? 3 : 2) && texts.last == "last")
  }

  @Test func shouldKeepWhatWasTypedInABlockAnotherDeviceRemoved() async throws {
    for typedLater in [false, true] {
      let (desks, page, block) = try await Self.desks(3)
      desks[typedLater ? 0 : 1].advance(by: 10)
      try await Self.type("typed on", in: block, page, on: desks[0])
      try await desks[1].edit(page) { tree in tree.remove(block) }
      try await Self.sync(desks)
      let conflicts = try await Self.expectSame(desks, page)
      let conflict = try #require(conflicts.first)
      #expect(conflicts.count == 1 && conflict.current == nil && conflict.kept == "typed on")
      try await ConflictWrites(desks[2].workspace).resolve([conflict.id], typedLater ? .useKept : .keepBoth)
      try await Self.sync(desks)
      #expect(try await Self.expectSame(desks, page).isEmpty)
      #expect(try await Self.texts(page, on: desks[1]) == ["typed on", "last"])
      #expect(try await desks[1].blocks(of: page).contains(block) == typedLater)
    }
  }

  @Test func shouldKeepNothingOfABlockThatWasRemovedAsItWas() async throws {
    let (desks, page, block) = try await Self.desks(2)
    try await desks[0].edit(page) { tree in tree.update(block) { $0.isChecked = true } }
    try await desks[1].edit(page) { tree in tree.remove(block) }
    try await Self.sync(desks)
    #expect(try await Self.expectSame(desks, page).isEmpty)
    #expect(try await Self.texts(page, on: desks[0]) == ["last"])
  }

  @Test func shouldKeepATextThatArrivedWhileItsBlockWasBeingRemoved() async throws {
    let (desks, page, block) = try await Self.desks(2)
    let base = try await desks[0].blocks(of: page)
    var edited = base
    edited.remove(block)
    try await Self.type("arrived", in: block, page, on: desks[1])
    try await desks[1].send(to: desks[0])
    let stored = try await desks[0].blocks(of: page)
    let rebased = edited.rebased(from: base, onto: stored)
    #expect(!rebased.contains(block))
    try await desks[0].workspace.write { moment, transaction in try BlockWrites.commit(rebased, from: stored, at: moment, in: &transaction) }
    #expect(try await Self.conflicts(on: desks[0]).map(\.kept) == ["arrived"])
    try await Self.sync(desks)
    #expect(try await Self.expectSame(desks, page).count == 1)
  }

  @Test func shouldKeepEveryTextThreeDevicesLost() async throws {
    let (desks, page, block) = try await Self.desks(3)
    for (index, desk) in desks.enumerated() {
      desk.advance(by: Double(index * 10))
      try await Self.type(RichText("from \(index)"), in: block, page, on: desk)
    }
    try await Self.sync(desks)
    let conflicts = try await Self.expectSame(desks, page)
    #expect(Set(conflicts.map(\.kept.plain)) == ["from 0", "from 1"] && conflicts.allSatisfy { $0.current == "from 2" })
    try await ConflictWrites(desks[1].workspace).resolve(conflicts.map(\.id), .keepBoth)
    try await Self.sync(desks)
    #expect(try await Self.expectSame(desks, page).isEmpty)
    let texts = try await Self.texts(page, on: desks[0])
    #expect(texts.first == "from 2" && texts.last == "last" && Set(texts[1..<3]) == ["from 0", "from 1"])
  }

  /// A device that was away for long hears of a text and of what replaced it together, or of the winner first; neither is a loss it should ask about again.
  @Test func shouldNotAskAgainAboutWhatWasSettledOrSeen() async throws {
    let (desks, page, block) = try await Self.desks(3)
    let near = Array(desks[..<2])
    try await Self.type("one", in: block, page, on: desks[0])
    try await Self.sync(near)
    desks[1].advance(by: 10)
    try await Self.type("one two", in: block, page, on: desks[1])
    try await Self.sync(near)
    try await Self.sync(desks)
    #expect(try await Self.expectSame(desks, page).isEmpty)
    try await Self.type("mine", in: block, page, on: desks[0])
    desks[1].advance(by: 10)
    try await Self.type("theirs", in: block, page, on: desks[1])
    try await Self.sync(near)
    let conflict = try #require(try await Self.expectSame(near, page).first)
    try await ConflictWrites(desks[0].workspace).resolve([conflict.id], .keepCurrent)
    try await Self.sync(desks)
    #expect(try await Self.expectSame(desks, page).isEmpty)
  }

  @Test func shouldLetGoOfAConflictWhoseTextIsBack() async throws {
    let (desks, page, block) = try await Self.desks(2)
    try await Self.type("mine", in: block, page, on: desks[0])
    desks[1].advance(by: 10)
    try await Self.type("theirs", in: block, page, on: desks[1])
    try await Self.sync(desks)
    desks[0].advance(by: 20)
    try await Self.type("mine", in: block, page, on: desks[0])
    #expect(try await Self.conflicts(on: desks[0]).isEmpty, "it is out of the list at once")
    try await ConflictKeeper(desks[0].workspace).keep()
    let live = try await desks[0].workspace.read { try $0.conflicts(on: page) }
    #expect(live.isEmpty)
  }

  @Test func shouldHideTheConflictsOfTheTrashAndDropThoseOfAPageThatIsGone() async throws {
    let (desks, page, block) = try await Self.desks(2)
    let desk = desks[0]
    let parent = try await desk.addPage("Parent")
    try await desk.workspace.write { _, transaction in try PageRecord.edit(page, in: &transaction) { $0.place = PagePlace(.page(parent), rank: .first) } }
    try await Self.type("mine", in: block, page, on: desk)
    desks[1].advance(by: 10)
    try await Self.type("theirs", in: block, page, on: desks[1])
    try await desks[1].send(to: desk)
    func trash(_ at: Int64?) async throws { try await desk.workspace.write { _, transaction in try PageRecord.edit(parent, in: &transaction) { $0.trashedAt = at } } }
    try await trash(1)
    #expect(try await ConflictKeeper(desk.workspace).keep() == 1)
    #expect(try await Self.conflicts(on: desk).isEmpty)
    #expect(try await desk.workspace.read { try ConflictList.count(in: $0) } == 0)
    try await trash(nil)
    let onPage = try await desk.workspace.read { try ConflictList.load(on: page, in: $0) }
    let onParent = try await desk.workspace.read { try ConflictList.load(on: parent, in: $0) }
    #expect(onPage.items.count == 1 && onParent.items.isEmpty)
    desks[1].advance(by: 10)
    try await Self.type("theirs again", in: block, page, on: desks[1])
    try await Self.type("mine again", in: block, page, on: desk)
    try await desks[1].send(to: desk)
    try await desk.workspace.write { _, transaction in try PageRecord.purge(page.ref, in: &transaction) }
    #expect(try await ConflictKeeper(desk.workspace).keep() == 0)
    #expect(try await Self.conflicts(on: desk).isEmpty)
  }

  @Test func shouldPutTheKeptTextBesideABlockThatHoldsNoTextNow() async throws {
    let (desks, page, block) = try await Self.desks(2)
    try await Self.type("mine", in: block, page, on: desks[0])
    desks[1].advance(by: 10)
    try await desks[1].edit(page) { tree in
      tree.update(block) {
        $0.type = .known(.divider)
        $0.text = .empty
      }
    }
    try await Self.sync(desks)
    let conflict = try #require(try await Self.expectSame(desks, page).first)
    #expect(conflict.type == .known(.divider) && conflict.current == .empty)
    try await ConflictWrites(desks[0].workspace).resolve([conflict.id], .useKept)
    let tree = try await desks[0].blocks(of: page)
    #expect(tree.ordered.map { tree[$0]?.type.known } == [.divider, .paragraph, .paragraph])
    #expect(try await Self.texts(page, on: desks[0]) == ["", "mine", "last"])
  }

  @Test func shouldFollowWhatSyncsLose() async throws {
    let (desks, page, block) = try await Self.desks(2)
    let desk = desks[0]
    let following = Task { try await ConflictKeeper(desk.workspace).follow() }
    defer { following.cancel() }
    try await Self.type("mine", in: block, page, on: desk)
    desks[1].advance(by: 10)
    try await Self.type("theirs", in: block, page, on: desks[1])
    try await desks[1].send(to: desk)
    for try await count in desk.workspace.observe(ConflictList.kinds, { try ConflictList.count(in: $0) }) where count == 1 { break }
    #expect(try await Self.conflicts(on: desk).map(\.kept) == ["mine"])
  }

  /// Three devices type, remove, sync by pairs and settle at random; in the end they agree, and every text typed was seen by a later one, is shown, or was asked about.
  @Test func shouldLoseNothingSilently() async throws {
    var generator = SeededGenerator(seed: 21)
    for _ in 0..<6 {
      let (desks, page, block) = try await Self.desks(3)
      var asked = Set<String>()
      var seen = [Set<String>](repeating: ["start"], count: 3)
      var typed = Set<String>()
      for step in 0..<14 {
        let index = Int.random(in: 0..<3, using: &generator)
        let desk = desks[index]
        desk.advance(by: Double.random(in: 1..<30, using: &generator))
        switch Int.random(in: 0..<7, using: &generator) {
        case 0...2:
          let tree = try await desk.blocks(of: page)
          guard let current = tree[block]?.text.plain else { continue }
          // Whoever types here has the text before it on the screen.
          seen[index].insert(current)
          try await Self.type(RichText("text \(step)"), in: block, page, on: desk)
          typed.insert("text \(step)")
        case 3:
          let tree = try await desk.blocks(of: page)
          if let current = tree[block]?.text.plain { seen[index].insert(current) }
          try await desk.edit(page) { tree in tree.remove(block) }
        default:
          let other = desks[(index + Int.random(in: 1...2, using: &generator)) % 3]
          try await desk.exchange(with: other)
          for device in [desk, other] {
            try await ConflictKeeper(device.workspace).keep()
            asked.formUnion(try await Self.conflicts(on: device).map(\.kept.plain))
          }
        }
      }
      try await Self.sync(desks)
      let conflicts = try await Self.expectSame(desks, page)
      asked.formUnion(conflicts.map(\.kept.plain))
      let shown = Set(try await Self.texts(page, on: desks[0]))
      let silent = typed.subtracting(asked).subtracting(shown).subtracting(seen.reduce([]) { $0.union($1) })
      #expect(silent.isEmpty)
      try await ConflictWrites(desks[1].workspace).resolve(conflicts.map(\.id), .keepBoth)
      try await Self.sync(desks)
      #expect(try await Self.expectSame(desks, page).isEmpty)
    }
  }
}
