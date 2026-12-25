import FolioCore
import Foundation
import ShadowCore
import Testing

@testable import Folio

@Suite("Blocks of a newer version", TestTimeLimit.standard)
@MainActor
struct NewerBlockTests {
  private static let attributes: JSONValue = [
    "color": "ultraviolet", "icon": ["hologram": 1], "align": "middle", "condition": ["key": "place", "is": "near"], "orbit": 7,
  ]

  private static func menu(_ block: BlockID, in bench: EditorBench) -> [BlockMenuItem] {
    let context = BlockContext(model: bench.model, surface: BlockSurface(), view: bench.view, layout: PageLayout(), isCompact: false)
    return BlockMenu(context: context, id: block).sections.flatMap(\.items)
  }

  private static func colors(_ block: BlockID, in bench: EditorBench) throws -> [BlockMenuItem] {
    guard case .menu(let sections) = try #require(menu(block, in: bench).first { $0.id == "color" }).action else { return [] }
    return sections.flatMap(\.items)
  }

  @Test func shouldNameWhatItCannotReadAndLeaveItThroughOtherEdits() async throws {
    let callout = Block(.callout, "Remember")
    let bench = try await EditorBench([callout])
    let future = Future(bench.workspace)
    try await future.write(["attributes": Self.attributes], to: callout.id.ref)
    try await bench.open()

    let newer = try #require(try Self.colors(callout.id, in: bench).first)
    #expect(newer.id == "newer" && newer.isOn == true && !newer.isEnabled && newer.title == String(localized: NewerVersion.name))
    #expect(try Self.colors(callout.id, in: bench).filter { $0.isOn == true }.map(\.id) == ["newer"], "no color is shown as the chosen one")

    // Words change, its sheets are saved with nothing chosen, and it is duplicated.
    bench.type("Remember this", in: callout.id)
    let shown = try #require(bench.model.editor.tree[callout.id]?.attributes)
    #expect(shown.iconDraft.isNewer && shown.conditionDraft.isNewer)
    bench.model.perform { editor in
      editor.updateAttributes(of: [callout.id]) { attributes in
        attributes.take(shown.iconDraft)
        attributes.take(shown.conditionDraft)
      }
    }
    bench.model.perform { $0.duplicate([callout.id]) }
    await bench.model.flush()
    #expect(bench.ids.count == 2)
    for id in bench.ids { #expect(try await future.field("attributes", of: id.ref) == Self.attributes) }
  }

  @Test func shouldReplaceOnlyWhatTheOwnerChooses() async throws {
    let callout = Block(.callout, "Remember")
    let bench = try await EditorBench([callout])
    let future = Future(bench.workspace)
    try await future.write(["attributes": Self.attributes], to: callout.id.ref)
    try await bench.open()
    guard case .run(let clear) = try #require(try Self.colors(callout.id, in: bench).first { $0.id == "color-none" }).action else {
      Issue.record("It opens a menu.")
      return
    }
    clear()
    var icon = try #require(bench.model.editor.tree[callout.id]?.attributes.iconDraft)
    icon.value = .emoji("🌱")
    bench.model.perform { [icon] editor in editor.updateAttributes(of: [callout.id]) { $0.take(icon) } }
    await bench.model.flush()
    #expect(
      try await future.field("attributes", of: callout.id.ref) == ["icon": PageIcon.emoji("🌱").stored, "align": "middle", "condition": ["key": "place", "is": "near"], "orbit": 7])
  }

  @Test func shouldTakeAwayWhatTheOwnerRemoves() async throws {
    let callout = Block(.callout, "Remember")
    let bench = try await EditorBench([callout])
    let future = Future(bench.workspace)
    try await future.write(["attributes": Self.attributes], to: callout.id.ref)
    try await bench.open()
    let shown = try #require(bench.model.editor.tree[callout.id]?.attributes)
    var (icon, condition) = (shown.iconDraft, shown.conditionDraft)
    icon.value = nil
    condition.value = nil
    bench.model.perform { [icon, condition] editor in
      editor.updateAttributes(of: [callout.id]) { attributes in
        attributes.take(icon)
        attributes.take(condition)
      }
    }
    await bench.model.flush()
    #expect(try await future.field("attributes", of: callout.id.ref) == ["color": "ultraviolet", "align": "middle", "orbit": 7])
  }

  @Test func shouldKeepABlockOfAnUnknownType() async throws {
    let (first, strange) = (Block(.paragraph, "One"), Block(.paragraph, "Words"))
    let bench = try await EditorBench([first, strange])
    let future = Future(bench.workspace)
    try await future.write(["type": "mind_map", "attributes": ["branches": 3]], to: strange.id.ref)
    try await bench.open()
    let block = try #require(bench.model.editor.tree[strange.id])
    #expect(BlockNames.title(of: block) == String(localized: NewerVersion.name))
    let items = Self.menu(strange.id, in: bench)
    #expect(!items.contains { $0.id == "turn-into" || $0.id == "color" }, "nothing that would make it something else")
    guard case .run(let up) = try #require(items.first { $0.id == "move-up" }).action else {
      Issue.record("It opens a menu.")
      return
    }
    up()
    #expect(bench.ids == [strange.id, first.id])
    await bench.model.flush()
    #expect(try await future.fields(["type", "attributes"], of: strange.id.ref) == ["type": "mind_map", "attributes": ["branches": 3]])
  }
}
