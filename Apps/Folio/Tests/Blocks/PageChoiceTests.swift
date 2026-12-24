import FolioCore
import Foundation
import ShadowCore
import Testing

@testable import Folio

@Suite("Page choice", TestTimeLimit.quick)
struct PageChoiceTests {
  private let here = PageID(UUID.v7())

  private func page(_ variant: PageVariant = .page, isLocked: Bool = false) -> PageSummary {
    PageSummary(id: PageID(UUID.v7()), variant: .known(variant), title: "Plan", isLocked: isLocked)
  }

  @Test func shouldOfferOnlyWhatSuitsTheQuestion() {
    let same = PageSummary(id: here, title: "Here")
    #expect(!PageChoice.suits(same, .link, from: here))
    #expect(PageChoice.suits(page(.database), .link, from: here))
    #expect(PageChoice.suits(page(isLocked: true), .mention, from: here))
    #expect(PageChoice.suits(page(.database), .database, from: here))
    #expect(!PageChoice.suits(page(), .database, from: here))
  }

  @Test func shouldMoveBlocksOnlyWhereTheyCanGo() {
    #expect(PageChoice.suits(page(), .move([]), from: here))
    #expect(!PageChoice.suits(page(.database), .move([]), from: here))
    #expect(!PageChoice.suits(page(isLocked: true), .move([]), from: here))
    #expect(!PageChoice.suits(PageSummary(id: here, title: "Here"), .move([]), from: here))
  }
}

@Suite("Moving blocks to a page", TestTimeLimit.quick)
@MainActor
struct BlockMovesTests {
  @Test func shouldPutBlocksAtTheEndOfAPageThatIsNotOpen() async throws {
    let bench = try await EditorBench([Block(.paragraph, "One")])
    let editors = PageEditors(workspace: bench.workspace) { _ in throw CocoaError(.fileNoSuchFile) }
    try await BlockMoves.append([BlockSketch.block(.toggle, "Toggle", [BlockSketch.block(.paragraph, "Inner")])], to: bench.page, editors: editors, workspace: bench.workspace)
    #expect(try await bench.stored() == ["One", "Toggle", "Inner"])
  }

  @Test func shouldLeaveTheMovedBlocksThereWhenTheMoveIsUndone() async throws {
    let source = try await EditorBench([Block(.paragraph, "Stays"), Block(.paragraph, "Moves")])
    try await source.open()
    let editors = PageEditors(workspace: source.workspace) { _ in throw CocoaError(.fileNoSuchFile) }
    let target = try await PageWrites(source.workspace).createPage(PageDraft(title: "Target")).page
    let moved = source.ids[1]
    try await BlockMoves.append(source.model.editor.copy([moved]), to: target, editors: editors, workspace: source.workspace)
    source.model.perform { $0.delete([moved]) }
    await source.model.flush()
    let saver = EditorSaver(source.workspace)
    var there = try await saver.open(target)
    there.insertText(" and grows", replacing: 5..<5, in: .text(try #require(there.tree.roots.last)), at: .now)
    _ = try await saver.save(try #require(there.beginCommit()))
    source.model.undo()
    await source.model.flush()
    #expect(try await source.stored() == ["Stays", "Moves"])
    let tree = try await saver.open(target).tree
    #expect(tree.roots.last.flatMap { tree[$0]?.text.plain } == "Moves and grows")
  }

  @Test func shouldMergeWithWhatIsTypedInAnotherWindow() async throws {
    let one = Block(.paragraph, "One")
    let bench = try await EditorBench([one])
    let editors = PageEditors(workspace: bench.workspace) { _ in throw CocoaError(.fileNoSuchFile) }
    let model = editors.model(for: bench.page)
    model.start()
    try await bench.until { model.phase != .loading }
    model.perform { $0.addLine(after: one.id) }
    try await BlockMoves.append([BlockSketch.block(.paragraph, "Moved")], to: bench.page, editors: editors, workspace: bench.workspace)
    try await bench.until { model.editor.outline.last == "Moved" }
    #expect(try await bench.stored() == ["One", "", "Moved"])
    await editors.close()
  }
}
