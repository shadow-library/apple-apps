import CoreGraphics
import FolioCore
import Foundation
import Testing

@testable import Folio

@Suite("Block drops", TestTimeLimit.quick)
struct BlockDropTests {
  private let one = BlockSketch.block(.paragraph, "One")
  private let two = BlockSketch.block(.paragraph, "Two")

  @Test func shouldAimAboveBelowAndBesideALine() {
    let editor = BlockSketch.editor([one, two])
    let frame = LineFrame(size: CGSize(width: 800, height: 40), start: 40, end: 760)
    func target(_ x: CGFloat, _ y: CGFloat, isMirrored: Bool = false) -> DropTarget? {
      frame.target(at: CGPoint(x: x, y: y), of: two.block.id, in: editor, dragging: [one.block.id], isMirrored: isMirrored)
    }
    #expect(target(300, 2) == DropTarget(two.block.id, .before))
    #expect(target(45, 38) == DropTarget(two.block.id, .after))
    #expect(target(300, 38) == DropTarget(two.block.id, .inside))
    #expect(target(755, 20) == DropTarget(two.block.id, .trailing))
    #expect(target(2, 20) == DropTarget(two.block.id, .leading))
    #expect(target(798, 20, isMirrored: true) == DropTarget(two.block.id, .leading))
  }

  @Test func shouldNotDropABlockOntoItself() {
    let holder = BlockSketch.block(.toggle, "Toggle", [two])
    let editor = BlockSketch.editor([one, holder])
    let frame = LineFrame(size: CGSize(width: 800, height: 40), start: 40, end: 760)
    #expect(frame.target(at: CGPoint(x: 300, y: 20), of: two.block.id, in: editor, dragging: [holder.block.id]) == nil)
  }

  @Test func shouldDrawTheLineWhereTheBlocksWouldStand() {
    let holder = BlockSketch.block(.toggle, "Toggle", [two])
    let tree = BlockSketch.editor([holder]).tree
    let line = two.block.id
    #expect(DropIndicator(line: line, target: DropTarget(line, .after), in: tree, isCompact: false).x == BlockMeasure.indent)
    #expect(DropIndicator(line: line, target: DropTarget(holder.block.id, .after), in: tree, isCompact: false).x == 0)
    #expect(DropIndicator(line: holder.block.id, target: DropTarget(holder.block.id, .inside), in: tree, isCompact: false).x == BlockMeasure.indent)
  }

  @Test func shouldSetFilesInTheirOrderAsOneStep() throws {
    var editor = BlockSketch.editor([one, two])
    let files = ["A", "B", "C"].map { BlockSketch.block(.paragraph, $0) }
    let selection = editor.put(files, after: one.block.id)
    #expect(editor.outline == ["One", "A", "B", "C", "Two"])
    #expect(selection == .caret(files[2].block.id, 1))
    editor.undo()
    #expect(editor.outline == ["One", "Two"])
    editor.redo()
    #expect(editor.outline == ["One", "A", "B", "C", "Two"])
  }

  @Test func shouldTakeThePlaceOfAnEmptyLine() {
    let empty = BlockSketch.block(.paragraph)
    var editor = BlockSketch.editor([one, empty, two])
    #expect(editor.put([BlockSketch.block(.paragraph, "A"), BlockSketch.block(.paragraph, "B")], after: empty.block.id) != nil)
    #expect(editor.outline == ["One", "A", "B", "Two"])
    #expect(editor.put([BlockSketch.block(.paragraph, "C")], after: nil) != nil)
    #expect(editor.outline == ["One", "A", "B", "Two", "C"])
    #expect(editor.put([], after: nil) == nil)
  }
}

@Suite("Block drags", TestTimeLimit.quick)
@MainActor
struct BlockDragTests {
  private let one = Block(.paragraph, "One")
  private let two = Block(.paragraph, "Two")
  private let three = Block(.paragraph, "Three")

  @Test func shouldTakeTheWholeSelectionOrTheBlockItself() async throws {
    let bench = try await EditorBench([one, two, three])
    try await bench.open()
    bench.model.select(.blocks([one.id, two.id]), in: bench.view)
    #expect(bench.model.dragged(from: two.id, in: bench.view) == [one.id, two.id])
    #expect(bench.model.dragged(from: three.id, in: bench.view) == [three.id])
    #expect(bench.model.selection == .blocks([three.id]))
  }

  @Test func shouldMoveWithinAPage() async throws {
    let bench = try await EditorBench([one, two, three])
    try await bench.open()
    let drag = BlockDrags.shared.begin([three.id], of: bench.model)
    defer { BlockDrags.shared.end(drag.id) }
    #expect(bench.model.accept(drag, copying: false, at: DropTarget(one.id, .before), in: bench.view))
    #expect(bench.ids == [three.id, one.id, two.id])
    #expect(bench.model.accept(drag, copying: true, at: DropTarget(two.id, .after), in: bench.view))
    #expect(bench.model.editor.outline == ["Three", "One", "Two", "Three"])
  }

  @Test func shouldLeaveTheOtherPageOnceTheyAreSavedHere() async throws {
    let from = try await EditorBench([one, two])
    let into = try await EditorBench([three])
    try await from.open()
    try await into.open()
    let drag = BlockDrags.shared.begin([two.id], of: from.model)
    defer { BlockDrags.shared.end(drag.id) }
    #expect(into.model.accept(drag, copying: false, at: DropTarget(three.id, .after), in: into.view))
    #expect(into.model.editor.outline == ["Three", "Two"])
    try await from.until { from.model.editor.outline == ["One"] }
    #expect(try await into.stored() == ["Three", "Two"])
  }

  @Test func shouldKnowADragOnlyByItsOwnMarkWhileItGoesOn() async throws {
    let bench = try await EditorBench([one])
    let drag = BlockDrags.shared.begin([one.id], of: bench.model)
    let mark = Data(drag.id.uuidString.utf8)
    #expect(BlockDrags.shared.drag(mark)?.id == drag.id)
    #expect(BlockDrags.shared.drag(Data(UUID().uuidString.utf8)) == nil)
    #expect(BlockDrags.shared.drag(nil) == nil)
    BlockDrags.shared.end(UUID())
    #expect(BlockDrags.shared.current != nil)
    BlockDrags.shared.end(drag.id)
    #expect(BlockDrags.shared.drag(mark) == nil)
  }

  @Test func shouldPutWordsAtTheEndWhenTheirTargetIsGone() async throws {
    let bench = try await EditorBench([one, two])
    try await bench.open()
    bench.model.perform { $0.delete([two.id]) }
    bench.model.drop([BlockSketch.block(.paragraph, "Late")], at: DropTarget(two.id, .before))
    #expect(bench.model.editor.outline == ["One", "Late"])
  }
}
