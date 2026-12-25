import Foundation
import ShadowCore
import Testing

@testable import FolioCore

/// Nothing keeps blocks from being nested far more deeply than anyone does it: a file can say so, and so can what two devices moved into one another. The words
/// survive that everywhere, and nothing that goes over them runs out of stack.
@Suite("Blocks nested without end", TestTimeLimit.standard)
struct DeepNestingTests {
  private static let holders: [BlockType] = [.callout, .quote, .toggle, .bulleted, .heading2, .numbered, .paragraph, .todo, .columns, .column, .conditional]

  /// A block in the one before it, and so on, of every kind that others nest in.
  private static func tree(_ page: PageID = .new(), of holders: [BlockType] = holders, levels: Int) -> BlockTree {
    var tree = BlockTree(page)
    var last: BlockID?
    for level in 0..<levels {
      let type = holders[level % holders.count]
      var block = Block(type, type == .columns || type == .column || type == .conditional ? .empty : RichText("w\(level)."))
      if type == .heading2 { block.attributes.isToggleable = level.isMultiple(of: 2) }
      tree.insert([BlockBranch(block)], at: BlockPosition(parent: last, index: 0))
      last = block.id
    }
    return tree
  }

  private static func words(_ tree: BlockTree) -> [String] { tree.ordered.compactMap { tree[$0]?.text.plain }.filter { !$0.isEmpty } }

  private static func missing(_ tree: BlockTree, in text: String) -> [String] { words(tree).filter { !text.contains($0) } }

  @Test func shouldGoOverATreeOfAnyDepth() throws {
    let tree = Self.tree(levels: 3_000)
    let (branches, isSame) = try SmallStack.run {
      let snapshot = PageSnapshot(PageContent(PageRecord(id: tree.page, createdAt: 1, title: "Deep", place: PagePlace(.workspace, rank: .first)), blocks: tree))
      let read = try PageSnapshot(stored: snapshot.stored, of: .new(), page: tree.page)
      return (tree.branches, read.blocks == tree && TreeDiff(from: tree, to: read.blocks).isSame)
    }
    let entries = FlatBranches(branches).entries
    #expect(entries.map(\.block.id) == tree.ordered)
    #expect(entries.map(\.depth).max() == FlatBranches.deepest)
    #expect(isSame)
  }

  @Test func shouldShowEveryLineOfATreeOfAnyDepth() throws {
    let tree = Self.tree(of: [.bulleted, .paragraph, .toggle], levels: 3_000)
    #expect(try SmallStack.run { tree.rows() }.map(\.depth) == Array(0..<3_000))
  }

  @Test func shouldCopyATreeOfAnyDepthAsItIs() throws {
    let tree = Self.tree(levels: 3_000)
    let page = PageRecord(id: tree.page, createdAt: 1, title: "Deep", place: PagePlace(.workspace, rank: .first))
    let ids = BundleIDs(of: ContentBundle(roots: [tree.page], pages: [tree.page: PageContent(page, blocks: tree)])) { UUID() }
    let copy = try SmallStack.run { tree.renamed(ids) }
    #expect(copy.rows().map(\.depth) == tree.rows().map(\.depth))
    #expect(Self.words(copy) == Self.words(tree))
    #expect(Set(copy.ordered).isDisjoint(with: tree.ordered))
  }

  @Test func shouldWriteEveryWordAtTheDeepestLevel() throws {
    let tree = Self.tree(levels: 300)
    let texts = try SmallStack.run {
      let branches = tree.branches
      return [MarkdownWriter.text(of: branches), HTMLWriter.document(branches), PlainTextWriter.text(of: branches), String(decoding: BlockClipboard.data(branches), as: UTF8.self)]
    }
    for text in texts { #expect(Self.missing(tree, in: text) == []) }
  }

  @Test func shouldReadEveryWordBack() throws {
    let tree = Self.tree(levels: 300)
    let (markdown, html) = (MarkdownWriter.text(of: tree.branches), HTMLWriter.document(tree.branches))
    let read = try SmallStack.run { [try MarkdownReader.read(markdown).branches, try HTMLReader.read(html).branches].map { BlockTree(.new(), $0) } }
    for read in read { #expect(Self.missing(tree, in: Self.words(read).joined(separator: "\n")) == []) }
  }

  @Test func shouldEditBlocksAtTheDeepestLevel() throws {
    let tree = Self.tree(levels: 300)
    let found = try SmallStack.run {
      var state = EditorState(tree)
      state.paste(tree.branches)
      return state.tree
    }
    #expect(found.ordered.count > tree.ordered.count)
  }

  /// The rest is done on worker threads, whose stacks are small on Apple's systems.
  @Test func shouldKeepEveryWordOutsideOfTheApp() async throws {
    let desk = try TestDesk()
    let page = try await desk.addPage("Deep")
    let tree = Self.tree(page, levels: 300)
    try await desk.edit(page) { $0 = tree }
    let copy = try await desk.pages.duplicate(page, suffix: " 2")
    #expect(Self.words(try await desk.blocks(of: copy)) == Self.words(tree))
    try await desk.pages.trash([copy])

    let versions = VersionWrites(desk.workspace)
    let version = try await versions.save(page, named: "Deep")
    try await desk.edit(page) { $0 = BlockTree(page) }
    _ = try await versions.restore(version)
    let restored = try await desk.blocks(of: page)
    #expect(restored.rows().map(\.depth) == tree.rows().map(\.depth) && Self.words(restored) == Self.words(tree))

    let printed = try await desk.printed(.workspace)
    #expect(Self.missing(tree, in: "\(printed)") == [])
    let pages = try await desk.export(.workspace, as: .html)
    #expect(Self.missing(tree, in: pages.words) == [])
    let files = try await desk.export(.workspace)
    #expect(Self.missing(tree, in: files.words) == [])
  }

  @Test func shouldBringBackAnExportThatWasChanged() async throws {
    let desk = try TestDesk()
    let page = try await desk.addPage("Deep")
    let tree = Self.tree(page, levels: 300)
    try await desk.edit(page) { $0 = tree }
    let files = try await desk.export(.workspace)
    var entries = files.entries
    for (path, data) in entries where path.hasSuffix(".md") { entries[path] = Data(String(decoding: data, as: UTF8.self).replacing("w0.", with: "changed.").utf8) }
    let other = try ImportDesk(seed: 2)
    let found = try await other.bring(try other.zip(entries, as: "Deep.zip"))
    let words = Self.words(try found.page("Deep").blocks)
    #expect(words.first == "changed." && Set(words) == Set(Self.words(tree).dropFirst() + ["changed."]))
  }
}
