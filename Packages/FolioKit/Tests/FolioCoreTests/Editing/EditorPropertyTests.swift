import Foundation
import ShadowCore
import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("Editor properties", TestTimeLimit.property)
struct EditorPropertyTests {
  private struct Failure: Error, CustomStringConvertible {
    let description: String
  }

  @Test func shouldKeepEveryWordAndTheShapeOfThePage() throws {
    try forAll(iterations: 150) { (generator: inout SeededGenerator) in
      var owner = RandomOwner()
      let ids = TestIDs(seed: generator.next())
      var editor = EditorState(owner.page(&generator), makeID: { ids.next() })
      let first = editor.tree
      var now = Date(timeIntervalSince1970: 0)
      for step in 0..<60 {
        let before = editor
        owner.act(on: &editor, &generator, at: now)
        now += Double.random(in: 0...2, using: &generator)
        let lost = RandomOwner.characters(of: before.tree).subtracting(RandomOwner.characters(of: editor.tree))
        let isUndoing = owner.last.hasPrefix("40 ") || owner.last.hasPrefix("41 ")
        guard isUndoing || lost.isSubset(of: owner.forgotten) else {
          throw Failure(description: "\(step): \(owner.last) lost \(lost.count) characters of\n\(before.sketch)\n---\n\(editor.sketch)")
        }
        if let fault = fault(in: editor) { throw Failure(description: "\(step): \(owner.last): \(fault)\n\(before.sketch)\n---\n\(editor.sketch)") }
        if owner.last.contains("order") { throw Failure(description: owner.last) }
      }
      while editor.redo() != nil {}
      let last = editor.tree
      while editor.undo() != nil {}
      guard editor.tree == first, !editor.isDirty else { throw Failure(description: "Undoing did not lead back to the first page") }
      while editor.redo() != nil {}
      guard editor.tree == last else { throw Failure(description: "Redoing did not lead back to the last page") }
    }
  }

  @Test func shouldBearADamagedPage() throws {
    try forAll(iterations: 150, seed: 7) { (generator: inout SeededGenerator) in
      var owner = RandomOwner()
      let page = PageID.new()
      let blocks = owner.branches(&generator, count: 2...8).map(\.block)
      let records = blocks.map { block in
        let parent = [nil, blocks.randomElement(using: &generator)?.id, .new()].randomElement(using: &generator) ?? nil
        return BlockRecord(
          id: block.id, place: BlockPlace(page: page, parent: parent, rank: .first), type: Int.random(in: 0...9, using: &generator) == 0 ? .unknown("newer") : block.type,
          text: BlockText(block.text, version: TextVersion()), attributes: block.attributes, isChecked: false)
      }
      var editor = EditorState(BlockTree(records: records, of: page))
      let first = editor.tree
      guard Self.hidden(in: editor.tree).isEmpty else { throw Failure(description: "Some blocks are not shown\n\(editor.sketch)") }
      for _ in 0..<30 {
        let before = RandomOwner.words(editor.tree.ordered, in: editor.tree)
        let old = editor.sketch
        owner.act(on: &editor, &generator)
        let isUndoing = owner.last.hasPrefix("40 ") || owner.last.hasPrefix("41 ")
        let lost = before.subtracting(RandomOwner.words(editor.tree.ordered, in: editor.tree))
        guard isUndoing || lost.isSubset(of: owner.forgotten), editor.tree.ordered.count == editor.tree.count else {
          throw Failure(description: "\(owner.last) damaged the page further\n\(old)\n---\n\(editor.sketch)")
        }
      }
      while editor.undo() != nil {}
      guard editor.tree == first, editor.tree.ordered == first.ordered else { throw Failure(description: "Undoing did not lead back to the first page") }
    }
  }

  /// The blocks that neither a line, nor a table, nor a row of columns shows.
  private static func hidden(in tree: BlockTree) -> Set<BlockID> {
    var shown = Set<BlockID>()
    func add(_ parent: BlockID?) {
      for row in tree.rows(in: parent) {
        shown.insert(row.id)
        if let grid = tree.table(row.id) { shown.formUnion(grid.rows) }
        for column in tree.columns(of: row.id) { add(column) }
      }
    }
    add(nil)
    return Set(tree.ordered.filter { tree.type(of: $0) != .column }).subtracting(shown)
  }

  @Test func shouldMendAnyBranches() throws {
    try forAll(iterations: 300, seed: 11) { (generator: inout SeededGenerator) in
      var owner = RandomOwner()
      let branches = owner.branches(&generator, count: 1...6)
      let raw = BlockTree(.new(), branches)
      let mended = EditorState(BlockTree(.new(), BranchRepair(newID: { .new() }).mended(branches, under: nil)))
      #expect(fault(in: mended) == nil)
      #expect(RandomOwner.words(mended.tree.ordered, in: mended.tree) == RandomOwner.words(raw.ordered, in: raw))
      var editor = mended
      editor.insert(branches, at: BlockPosition(index: 0))
      #expect(Set(editor.tree.ordered).count == editor.tree.count && fault(in: editor) == nil)
    }
  }

  /// Two devices edit one page at the same time, each saving and syncing when it happens to.
  @Test(arguments: 0..<12) func shouldConverge(_ seed: UInt64) async throws {
    var generator = SeededGenerator(seed: seed)
    let desks = [try TestDesk(seed: seed * 2 + 1), try TestDesk(seed: seed * 2 + 2)]
    var owners = [RandomOwner(), RandomOwner(first: 0x8000)]
    let page = try await desks[0].addPage("Page", owners[0].page(&generator, blocks: 2...5).branches)
    try await desks[0].send(to: desks[1])
    let savers = desks.map { EditorSaver($0.workspace) }
    var editors = [try await savers[0].open(page), try await savers[1].open(page)]
    for _ in 0..<60 {
      let index = Int.random(in: 0...1, using: &generator)
      desks[index].advance(by: 1)
      switch Int.random(in: 0..<10, using: &generator) {
      case 0...5: owners[index].act(on: &editors[index], &generator, at: desks[index].now)
      case 6:
        guard let commit = editors[index].beginCommit() else { continue }
        owners[index].act(on: &editors[index], &generator, at: desks[index].now)
        if Bool.random(using: &generator) { editors[index].rebase(onto: try await savers[index].reading(page)) }
        editors[index].committed(try await savers[index].save(commit))
      case 7:
        try await editors[index].save(with: savers[index])
      case 8: try await desks[index].send(to: desks[1 - index])
      default: editors[index].rebase(onto: try await savers[index].reading(page))
      }
      if let fault = Self.isConsistent(editors[index]) { Issue.record("\(owners[index].last): \(fault)") }
    }
    for index in 0...1 { try await editors[index].save(with: savers[index]) }
    try await desks[0].exchange(with: desks[1])
    for index in 0...1 { editors[index].rebase(onto: try await savers[index].reading(page)) }
    #expect(editors[0].tree == editors[1].tree && !editors[0].isDirty && !editors[1].isDirty)
    let stored = try await desks[0].blocks(of: page)
    #expect(editors[0].tree == stored)
    #expect(try await desks[1].blocks(of: page) == stored)
  }

  /// Merging two edits can leave a shape neither device made, which the page shows all the same; the editor itself has to stay sound.
  private static func isConsistent(_ editor: EditorState) -> String? {
    guard editor.tree.ordered.count == editor.tree.count else { return "a block is out of reach" }
    guard editor.dirtyBlocks == Set(BlockPatch(from: editor.base, to: editor.tree).entries.keys) else { return "the dirty blocks are not those that changed" }
    guard case .text(let current) = editor.selection else { return nil }
    return editor.tree.text(at: current.place).map { $0.fitted(current.range) == current.range } ?? false ? nil : "the selection is not in its text"
  }

  @Test func shouldHandleALongPage() {
    let page = PageID.new()
    var editor = EditorState(
      BlockTree(
        page, (0..<1000).map { number in BlockBranch(Block(.bulleted, RichText("Item \(number)")), (0..<4).map { BlockBranch(Block(.paragraph, RichText("Line \($0)"))) }) }))
    #expect(editor.tree.count == 5000 && editor.rows.count == 5000)
    let clock = ContinuousClock()
    let ids = editor.tree.roots
    editor.focusEnd()
    let typing = clock.measure { for _ in 0..<100 { editor.type("a") } }
    let structure = clock.measure {
      editor.selectAll()
      editor.toggle(.bold)
      editor.move(Array(ids[500...]), to: BlockPosition(index: 0))
      editor.indent(ids)
      editor.outdent(ids)
      editor.duplicate(ids)
      editor.delete(ids)
      while editor.undo() != nil {}
    }
    #expect(typing < .seconds(5) && structure < .seconds(60), "typing took \(typing), the rest \(structure)")
  }
}

extension EditorSaver {
  /// One reading as `changes` gives it.
  func reading(_ page: PageID) async throws -> StoredBlocks {
    for try await stored in changes(of: page) { return stored }
    throw CancellationError()
  }
}
