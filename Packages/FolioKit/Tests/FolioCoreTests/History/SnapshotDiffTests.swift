import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("SnapshotDiff", TestTimeLimit.standard)
struct SnapshotDiffTests {
  private static func tree(_ texts: [RichText]) -> (tree: BlockTree, ids: [BlockID]) {
    let blocks = texts.map { Block(.paragraph, $0) }
    return (BlockTree(.new(), blocks.map { BlockBranch($0) }), blocks.map(\.id))
  }

  @Test func shouldSayWhatHappenedToEachBlock() {
    let (old, ids) = Self.tree(["zero", "one", "two", "three", "four"])
    var new = old
    new.update(ids[0]) { $0.text = "zero more" }
    new.remove(ids[1])
    new.update(ids[2]) { $0.type = .known(.heading1) }
    new.move([ids[4]], to: BlockPosition(index: 0))
    let added = Block(.todo, "added")
    new.insert([BlockBranch(added)], at: BlockPosition(index: 3))
    let diff = TreeDiff(from: old, to: new)
    #expect(diff.blocks.map(\.id) == [ids[4], ids[0], ids[1], ids[2], added.id, ids[3]])
    #expect(diff.blocks.map(\.kind) == [.moved, .changed, .removed, .changed, .added, .same])
    #expect(TextDiffTests.line(diff.blocks[1].text) == "zero{+ more+}")
    #expect(diff.blocks[1].parts == .words && diff.blocks[3].parts == .type)
    #expect(diff.count(.changed) == 2 && !diff.isSame)
    #expect(TreeDiff(from: old, to: old).isSame)
  }

  @Test func shouldKeepARemovedBranchTogetherAndShowAChildThatGotAway() {
    let (parent, first, second) = (Block(.toggle, "parent"), Block(.paragraph, "first"), Block(.paragraph, "second"))
    let old = BlockTree(.new(), [BlockBranch(Block(.paragraph, "top")), BlockBranch(parent, [BlockBranch(first), BlockBranch(second)])])
    var new = old
    new.move([second.id], to: BlockPosition(index: 0))
    new.remove(parent.id)
    let diff = TreeDiff(from: old, to: new)
    #expect(diff.blocks.map(\.kind) == [.moved, .same, .removed, .removed])
    #expect(diff.blocks.map(\.depth) == [0, 0, 0, 1])
  }

  @Test func shouldCallOnlyTheBlockThatMovedMoved() {
    let (old, ids) = Self.tree((0..<6).map { RichText("\($0)") })
    var new = old
    new.move([ids[0]], to: BlockPosition(index: 6))
    #expect(TreeDiff(from: old, to: new).blocks.filter(\.isMoved).map(\.id) == [ids[0]])
  }

  @Test func shouldCompareTableCellsAndCaptions() {
    var before = BlockAttributes()
    before.cells = ["a": "one", "b": "two"]
    let row = Block(.tableRow, attributes: before)
    let old = BlockTree(.new(), [BlockBranch(row)])
    var new = old
    new.update(row.id) {
      $0.attributes.cells = ["a": "one", "b": "three", "c": "four"]
      $0.attributes.caption = "said"
    }
    let change = TreeDiff(from: old, to: new).blocks[0]
    #expect(change.parts == .words)
    #expect(change.cells.mapValues(TextDiffTests.line) == ["b": "[-two-]{+three+}", "c": "{+four+}"])
    #expect(TextDiffTests.line(change.caption) == "{+said+}")
  }

  @Test func shouldFoldWhatIsFarFromAChange() {
    let (old, ids) = Self.tree((0..<20).map { RichText("\($0)") })
    var new = old
    new.update(ids[10]) { $0.isChecked = true }
    let sections = TreeDiff(from: old, to: new).sections()
    #expect(sections.count == 3)
    guard case .folded(let head) = sections[0], case .shown(let middle) = sections[1], case .folded(let tail) = sections[2] else {
      Issue.record("not folded around the change")
      return
    }
    #expect(head.map(\.id) == Array(ids[..<8]) && middle.map(\.id) == Array(ids[8...12]) && tail.map(\.id) == Array(ids[13...]))
    #expect(TreeDiff(from: old, to: old).sections().count == 1)
    #expect(TreeDiff(from: BlockTree(.new()), to: BlockTree(.new())).sections().isEmpty)
  }

  @Test func shouldListEveryBlockOfBothTreesOnce() throws {
    try forAll { (generator: inout SeededGenerator) in
      var old = BlockTree(.new())
      for _ in 0..<15 { BlockTreeTests.randomEdit(&old, using: &generator) }
      var new = old
      for _ in 0..<8 { BlockTreeTests.randomEdit(&new, using: &generator) }
      Self.expectWhole(TreeDiff(from: old, to: new), from: old, to: new)
    }
  }

  /// Apart from the property: the compiler mixes up the closures of a condition and of the closure it stands in.
  private static func expectWhole(_ diff: TreeDiff, from old: BlockTree, to new: BlockTree) {
    let here = diff.blocks.filter { $0.after != nil }
    let known = diff.blocks.filter { $0.before != nil }
    let unmoved = Set(here.filter { $0.before != nil && !$0.isMoved }.map(\.id))
    let misplaced = here.filter { $0.depth != new.ancestors(of: $0.id).count }
    #expect(here.map(\.id) == new.ordered)
    #expect(Set(known.map(\.id)) == Set(old.ordered))
    #expect(Set(diff.blocks.map(\.id)).count == diff.blocks.count)
    #expect(misplaced.isEmpty)
    for parent in [nil] + new.placed.keys.map(Optional.some) {
      let (before, after) = (old.children(of: parent).filter(unmoved.contains), new.children(of: parent).filter(unmoved.contains))
      #expect(before == after)
    }
  }

  @Test func shouldCompareADatabase() throws {
    let desk = try TestDesk()
    let bundle = ContentBundleTests.sample(desk.workspace.moment())
    let content = try #require(bundle.pages.values.first { $0.database != nil })
    let old = PageSnapshot(content)
    var changed = content
    changed.page.title = "Work"
    changed.database?.properties[0].name = "State"
    changed.database?.options.removeAll()
    let removed = try #require(changed.database?.properties.last)
    changed.database?.properties.removeLast()
    let property = PropertyRecord(id: .new(), database: content.page.id, name: "Due", type: .date, rank: removed.rank)
    changed.database?.properties.append(property)
    let diff = SnapshotDiff(from: old, to: PageSnapshot(changed))
    #expect(TextDiffTests.line(diff.title) == "[-Tasks-]{+Work+}")
    #expect(diff.definitions.map(\.kind) == [.changed, .added, .removed, .removed])
    #expect(diff.definitions.map(\.name) == ["State", "Due", "Copy", "Done"])
    #expect(SnapshotDiff(from: old, to: old).isSame)
  }
}
