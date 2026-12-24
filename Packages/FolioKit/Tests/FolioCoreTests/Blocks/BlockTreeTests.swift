import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("BlockTree", TestTimeLimit.standard)
struct BlockTreeTests {
  private static func sample() -> (tree: BlockTree, ids: [BlockID]) {
    let ids = (0..<6).map { _ in BlockID.new() }
    func block(_ index: Int) -> Block { Block(id: ids[index], .paragraph, RichText("\(index)")) }
    let tree = BlockTree(.new(), [BlockBranch(block(0), [BlockBranch(block(1)), BlockBranch(block(2), [BlockBranch(block(3))])]), BlockBranch(block(4)), BlockBranch(block(5))])
    return (tree, ids)
  }

  @Test func shouldListBlocksInReadingOrder() {
    let (tree, ids) = Self.sample()
    #expect(tree.ordered == ids)
    #expect(tree.subtree(of: ids[2]) == [ids[2], ids[3]])
    #expect(tree.ancestors(of: ids[3]) == [ids[2], ids[0]])
    #expect(tree.position(of: ids[4]) == BlockPosition(index: 1))
  }

  @Test func shouldMoveABlockWithItsChildrenButNeverIntoItself() {
    var (tree, ids) = Self.sample()
    let before = tree
    tree.move([ids[0]], to: BlockPosition(parent: ids[3], index: 0))
    #expect(tree == before)
    tree.move([ids[2]], to: BlockPosition(index: 3))
    #expect(tree.ordered == [ids[0], ids[1], ids[4], ids[5], ids[2], ids[3]])
    tree.move([ids[0], ids[4]], to: BlockPosition(index: 3))
    #expect(tree.roots == [ids[5], ids[0], ids[4], ids[2]])
  }

  @Test func shouldUndoAndRedoAnyEdit() throws {
    try forAll { (generator: inout SeededGenerator) in
      var tree = BlockTree(.new())
      var steps = [(tree: BlockTree, patch: BlockPatch)]()
      for _ in 0..<40 {
        let before = tree
        Self.randomEdit(&tree, using: &generator)
        steps.append((before, BlockPatch(from: before, to: tree)))
      }
      let last = tree
      for step in steps.reversed() {
        tree = tree.applying(step.patch.inverse)
        #expect(tree == step.tree)
      }
      for step in steps { tree = tree.applying(step.patch) }
      #expect(tree == last)
    }
  }

  @Test func shouldKeepBothSidesOfARebase() {
    let (base, ids) = Self.sample()
    var mine = base
    mine.update(ids[1]) { $0.text = "mine" }
    mine.update(ids[4]) { $0.type = .known(.heading1) }
    var stored = base
    stored.update(ids[1]) { $0.isChecked = true }
    stored.update(ids[4]) { $0.text = "theirs" }
    stored.remove(ids[5])
    let merged = mine.rebased(from: base, onto: stored)
    #expect(merged[ids[1]]?.text == "mine" && merged[ids[1]]?.isChecked == true)
    #expect(merged[ids[4]]?.text == "theirs" && merged[ids[4]]?.type.known == .heading1)
    #expect(merged[ids[5]] == nil)
  }

  @Test func shouldBringBackABlockEditedHereAndRemovedElsewhere() {
    let (base, ids) = Self.sample()
    var mine = base
    mine.update(ids[5]) { $0.text = "still writing" }
    var stored = base
    stored.remove(ids[5])
    #expect(mine.rebased(from: base, onto: stored)[ids[5]]?.text == "still writing")
  }

  @Test func shouldNotUndoWhatAnotherDeviceWroteSince() {
    let (base, ids) = Self.sample()
    var mine = base
    mine.update(ids[1]) { $0.text = "mine" }
    let patch = BlockPatch(from: base, to: mine)
    var stored = mine
    stored.update(ids[1]) { $0.text = "theirs" }
    #expect(stored.applying(patch.inverse)[ids[1]]?.text == "theirs")
  }

  @Test func shouldShowEveryBlockOfADamagedTree() {
    let page = PageID.new()
    let ids = (0..<4).map { _ in BlockID.new() }.sorted()
    func record(_ index: Int, parent: BlockID?) -> BlockRecord {
      BlockRecord(id: ids[index], place: BlockPlace(page: page, parent: parent, rank: .first), type: .known(.paragraph), text: BlockText(""))
    }
    let records = [record(0, parent: ids[1]), record(1, parent: ids[0]), record(2, parent: .new()), record(3, parent: nil)]
    let tree = BlockTree(records: records, of: page)
    #expect(tree.ordered == [ids[3], ids[2], ids[0], ids[1]])
    #expect(BlockTree(records: records.reversed(), of: page) == tree)
  }

  static func randomEdit(_ tree: inout BlockTree, using generator: inout SeededGenerator) {
    let ids = tree.ordered
    let id = ids.randomElement(using: &generator)
    switch Int.random(in: 0..<6, using: &generator) {
    case 0, 1:
      let parent = Bool.random(using: &generator) ? id : nil
      let index = Int.random(in: 0...tree.children(of: parent).count, using: &generator)
      tree.insert([BlockBranch(Block(.paragraph, RichText("\(ids.count)")), [BlockBranch(Block(.todo))])], at: BlockPosition(parent: parent, index: index))
    case 2:
      if let id { tree.remove(id) }
    case 3:
      if let id {
        let parent = ids.randomElement(using: &generator)
        tree.move([id], to: BlockPosition(parent: parent, index: Int.random(in: 0...3, using: &generator)))
      }
    case 4:
      if let id { tree.update(id) { $0.text.append("x") } }
    default:
      if let id { tree.update(id) { $0.isChecked.toggle() } }
    }
  }
}
