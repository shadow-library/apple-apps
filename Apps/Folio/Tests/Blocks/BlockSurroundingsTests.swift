import CoreGraphics
import FolioCore
import Testing

@testable import Folio

@Suite("Block surroundings", TestTimeLimit.quick)
struct BlockSurroundingsTests {
  private func lines(_ branches: [BlockBranch], isCompact: Bool = false) -> [BlockSurroundings] {
    let tree = BlockSketch.editor(branches).tree
    return tree.rows().map { BlockSurroundings(of: $0, in: tree, isCompact: isCompact) }
  }

  @Test func shouldSetNestedBlocksInByOneLevelEach() {
    let deep = BlockSketch.block(.bulleted, "Third")
    let made = lines([BlockSketch.block(.bulleted, "First", [BlockSketch.block(.bulleted, "Second", [deep])])])
    #expect(made.map(\.leading) == [0, BlockMeasure.indent, BlockMeasure.indent * 2])
    #expect(made.allSatisfy { $0.bands.isEmpty })
    #expect(made.map(\.isHollow) == [false, false, true])
  }

  @Test func shouldRunABarAlongEverythingInAQuote() {
    let made = lines([
      BlockSketch.block(.quote, "Quote", [BlockSketch.block(.paragraph, "Middle"), BlockSketch.block(.paragraph, "End")]), BlockSketch.block(.paragraph, "After"),
    ])
    #expect(made.map(\.bands.count) == [1, 1, 1, 0])
    #expect(made[0].bands[0].topInset != nil)
    #expect(made[0].bands[0].bottomInset == nil)
    #expect(made[1].bands[0].topInset == nil)
    #expect(made[1].bands[0].bottomInset == nil)
    #expect(made[2].bands[0].bottomInset != nil)
    #expect(made[1].leading == BlockMeasure.barInset)
  }

  @Test func shouldEndAnInnerCalloutBeforeTheOuterOne() throws {
    let made = lines([BlockSketch.block(.callout, "Outer", [BlockSketch.block(.callout, "Inner", [BlockSketch.block(.paragraph, "Last")])])])
    let bands = try #require(made.last).bands
    #expect(bands.count == 2)
    let outer = try #require(bands[0].bottomInset)
    let inner = try #require(bands[1].bottomInset)
    #expect(inner > outer)
    #expect(try #require(made.last).bottom > inner)
    #expect(bands[1].trailing == BlockMeasure.calloutPadding)
  }

  @Test func shouldEndABandAtAFoldedHolder() {
    let quote = BlockSketch.block(.quote, "Quote", [BlockSketch.block(.toggle, "Toggle", [BlockSketch.block(.paragraph, "Hidden")])])
    let tree = BlockSketch.editor([quote]).tree
    let rows = tree.rows(folded: Set(tree.rows().map(\.id)))
    let last = rows.last.map { BlockSurroundings(of: $0, in: tree, isCompact: false) }
    #expect(rows.count == 2)
    #expect(last?.bands.first?.bottomInset != nil)
  }

  @Test func shouldLeaveRoomForWordsOnAPhoneHoweverDeepItGoes() {
    var branch = BlockSketch.block(.paragraph, "Deepest")
    for _ in 0..<12 { branch = BlockSketch.block(.bulleted, "Level", [branch]) }
    let compact = lines([branch], isCompact: true)
    let regular = lines([branch])
    #expect((compact.last?.leading ?? 0) < 150)
    #expect(regular.last?.leading == BlockMeasure.indent * 12)
    #expect(zip(compact, compact.dropFirst()).allSatisfy { $0.leading < $1.leading })
  }

  @Test func shouldStartAnewInAColumn() {
    let inside = BlockSketch.block(.paragraph, "Inside")
    let row = BlockSketch.row([[inside], [BlockSketch.block(.paragraph, "Beside")]])
    let tree = BlockSketch.editor([BlockSketch.block(.toggle, "Holder", [row])]).tree
    #expect(BlockSurroundings.outer(of: inside.block.id, in: tree, isCompact: false) == 0)
    #expect(BlockSurroundings.outer(of: row.block.id, in: tree, isCompact: false) == BlockMeasure.indent)
    #expect(BlockSurroundings.inner(of: inside.block.id, in: tree, isCompact: false) == BlockMeasure.indent)
  }
}
