import FolioCore
import Foundation
import Testing

@testable import Folio

@Suite("Block menu", TestTimeLimit.quick)
@MainActor
struct BlockMenuTests {
  private func menu(_ block: Block, selecting ids: [BlockID] = [], in bench: EditorBench) -> [BlockMenuItem] {
    if !ids.isEmpty { bench.model.select(.blocks(ids), in: bench.view) }
    let context = BlockContext(model: bench.model, surface: BlockSurface(), view: bench.view, layout: PageLayout(), isCompact: false)
    return BlockMenu(context: context, id: block.id).sections.flatMap(\.items)
  }

  private func run(_ id: String, in items: [BlockMenuItem]) throws {
    guard case .run(let action) = try #require(items.first { $0.id == id }).action else { return }
    action()
  }

  @Test func shouldOfferEverythingADragDoes() async throws {
    let (one, two) = (Block(.paragraph, "One"), Block(.paragraph, "Two"))
    let bench = try await EditorBench([one, two])
    try await bench.open()
    let items = menu(two, in: bench)
    #expect(Set(["move-up", "move-down", "indent", "outdent", "move-to-page", "duplicate", "delete"]).isSubset(of: items.map(\.id)))
    #expect(Set(items.map(\.id)).count == items.count)
    try run("move-up", in: items)
    #expect(bench.ids == [two.id, one.id])
  }

  @Test func shouldActOnTheSelectionTheBlockIsIn() async throws {
    let blocks = ["One", "Two", "Three"].map { Block(.paragraph, RichText($0)) }
    let bench = try await EditorBench(blocks)
    try await bench.open()
    let items = menu(blocks[0], selecting: [blocks[0].id, blocks[1].id], in: bench)
    #expect(!items.contains { $0.id == "copy-link" })
    try run("delete", in: items)
    #expect(bench.model.editor.tree.contains(blocks[2].id))
    #expect(bench.ids == [blocks[2].id])
  }

  @Test func shouldLeaveTheSelectionAloneWhenOpenedElsewhere() async throws {
    let blocks = ["One", "Two"].map { Block(.paragraph, RichText($0)) }
    let bench = try await EditorBench(blocks)
    try await bench.open()
    try run("delete", in: menu(blocks[1], selecting: [blocks[0].id], in: bench))
    #expect(bench.ids == [blocks[0].id])
  }

  @Test func shouldSetHowAPictureStands() async throws {
    var image = Block(.image)
    image.attributes.file = BlockFiles.picture()
    let bench = try await EditorBench([image])
    try await bench.open()
    let align = try #require(menu(image, in: bench).first { $0.id == "align" })
    guard case .menu(let sections) = align.action else {
      Issue.record("The sides are a menu")
      return
    }
    try run("align-center", in: sections.flatMap(\.items))
    #expect(bench.model.editor.tree[image.id]?.attributes.alignment == .center)
  }
}
