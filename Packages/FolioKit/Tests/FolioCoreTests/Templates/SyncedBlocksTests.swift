import Foundation
import ShadowCore
import Testing

@testable import FolioCore

@Suite("SyncedBlocks", TestTimeLimit.standard)
struct SyncedBlocksTests {
  private static func shown(_ content: SyncedContent, _ template: TemplateID?, inside path: [TemplateID] = []) -> SyncedContent.Source? {
    if case .shown(let source) = content.state(of: template, inside: path) { source } else { nil }
  }

  private static func load(_ page: PageID, _ desk: TestDesk) async throws -> SyncedContent { try await desk.workspace.read { try SyncedContent.load(on: page, in: $0) } }

  private static func outline(_ page: PageID, _ desk: TestDesk) async throws -> [String] { TemplateEngineTests.outline(try await desk.blocks(of: page)) }

  @Test func shouldShowAReusableBlockInEveryPlace() async throws {
    let desk = try TestDesk()
    let footer = try await desk.addReusable("Footer", ["Thanks"])
    let outer = try await desk.addReusable("Outer", ["Before"])
    try await desk.synced.insert(footer.id, into: outer.root)
    let page = try await desk.addPage("Page")
    let other = try await desk.addPage("Other")
    try await desk.synced.insert(outer.id, into: page)
    try await desk.synced.insert(footer.id, into: other)
    let content = try await Self.load(page, desk)
    let source = try #require(Self.shown(content, outer.id))
    #expect(source.name == "Outer" && source.page == outer.root && !source.isDeleted && source.blocks.count == 2)
    #expect(Self.shown(content, footer.id, inside: [outer.id])?.blocks.count == 1)
    #expect(content.state(of: nil) == .gone && content.state(of: TemplateID(UUID.v7())) == .gone)
    try await desk.edit(footer.root) { tree in tree.insert([TemplateRunnerTests.line("More")], at: BlockPosition(index: 1)) }
    for place in [page, other] { #expect(try await Self.shown(Self.load(place, desk), footer.id)?.blocks.count == 2) }
    let uses = try await desk.workspace.read { try SyncedUses.load(of: footer.id, in: $0) }
    #expect(Set(uses.pages) == [outer.root, other])
  }

  @Test func shouldRefuseABlockThatWouldShowItself() async throws {
    let desk = try TestDesk()
    let templates = [try await desk.addReusable("A", ["a"]), try await desk.addReusable("B", ["b"]), try await desk.addReusable("C", ["c"])]
    try await desk.synced.insert(templates[1].id, into: templates[0].root)
    try await desk.synced.insert(templates[2].id, into: templates[1].root)
    for template in templates { #expect(await reason { _ = try await desk.synced.insert(template.id, into: templates[2].root) } == .templateSyncedLoop) }
    #expect(await reason { _ = try await desk.synced.block(templates[0].id, for: templates[1].root) } == .templateSyncedLoop)
    #expect(await reason { _ = try await desk.runner.insert(templates[0].id, into: templates[2].root) } == .templateSyncedLoop, "a copy would bring the loop in")
    try await desk.synced.insert(templates[2].id, into: templates[0].root)
    let page = try await desk.addTemplate("Page")
    #expect(await reason { _ = try await desk.synced.insert(page.id, into: templates[0].root) } == .templateWrongVariant)
  }

  @Test func shouldNoticeALoopTwoDevicesMadeTogether() async throws {
    let (desk, other) = (try TestDesk(), try TestDesk(seed: 2))
    let (first, second) = (try await desk.addReusable("A", ["a"]), try await desk.addReusable("B", ["b"]))
    let page = try await desk.addPage("Page")
    try await desk.synced.insert(first.id, into: page)
    try await desk.send(to: other)
    try await desk.synced.insert(second.id, into: first.root)
    try await other.synced.insert(first.id, into: second.root)
    try await desk.exchange(with: other)
    let content = try await Self.load(page, desk)
    #expect(Self.shown(content, first.id) != nil && Self.shown(content, second.id, inside: [first.id]) != nil)
    #expect(content.state(of: first.id, inside: [first.id, second.id]) == .loop)
    let own = try await Self.load(first.root, desk)
    #expect(own.state(of: first.id, inside: [second.id]) == .loop && Self.shown(own, second.id) != nil)
    let synced = try #require(try await desk.blocks(of: page).roots.first)
    try await desk.synced.unlink(synced, on: page)
    #expect(try await Self.outline(page, desk) == ["a", ""])
    #expect(try await desk.workspace.read { try TemplateContent.load(first.id, in: $0) }.bundle.pages.count == 1)
  }

  @Test func shouldTurnASyncedBlockIntoACopy() async throws {
    let desk = try TestDesk()
    let footer = try await desk.addReusable("Footer", ["Written {{today}}"])
    try await desk.edit(footer.root) { tree in tree.insert([BlockBranch(Block(.toggle, "more"), [TemplateRunnerTests.line("inner")])], at: BlockPosition(index: 1)) }
    let child = try await desk.addPage("Child", in: .page(footer.root))
    let before = BlockID.new()
    let page = try await desk.addPage("Page", [TemplateRunnerTests.line("before", id: before), TemplateRunnerTests.line("after")])
    let synced = try await desk.synced.insert(footer.id, into: page, after: before)
    let base = try await desk.blocks(of: page)
    let copies = try await desk.synced.unlink(synced, on: page)
    #expect(try await Self.outline(page, desk) == ["before", "Written {{today}}", "more", "-inner", "after"], "a copy shows what was shown")
    #expect(copies.count == 2)
    #expect(try await desk.pages(in: .page(page)).map(\.title) == ["Child"])
    #expect(try await desk.page(child) != nil)
    #expect(await reason { try await desk.synced.unlink(synced, on: page) } == .absent)

    // Undone in the editor and done once more.
    let current = try await desk.blocks(of: page)
    try await desk.workspace.write { moment, transaction in _ = try BlockWrites.commit(base, from: current, at: moment, in: &transaction) }
    #expect(try await Self.outline(page, desk) == ["before", "", "after"])
    #expect(try await desk.synced.unlink(synced, on: page) == copies)
    #expect(try await Self.outline(page, desk) == ["before", "Written {{today}}", "more", "-inner", "after"])
    #expect(try await desk.pages(in: .page(page)).count == 1)
  }

  @Test func shouldCopyADeletedReusableBlockIntoItsPlacesBeforeItGoes() async throws {
    let (desk, other) = (try TestDesk(), try TestDesk(seed: 2))
    let footer = try await desk.addReusable("Footer", ["Thanks"])
    let (page, trashed) = (try await desk.addPage("Page"), try await desk.addPage("Trashed"))
    for place in [page, page, trashed] { try await desk.synced.insert(footer.id, into: place) }
    try await desk.editPage(trashed) { $0.trashedAt = 1 }
    try await desk.editPage(page) { $0.isLocked = true }
    try await desk.templates.delete(footer.id)
    try await desk.send(to: other)
    #expect(try await Self.shown(Self.load(page, desk), footer.id)?.isDeleted == true)
    #expect(await reason { _ = try await desk.synced.block(footer.id, for: page) } == .absent)
    for device in [desk, other] {
      device.advance(by: 31 * 86_400)
      #expect(try await device.templates.purgeExpired(by: .trusted) == 1)
      #expect(try await Self.outline(page, device) == ["Thanks", "Thanks"])
      #expect(try await Self.outline(trashed, device) == ["Thanks"])
    }
    try await desk.exchange(with: other)
    for device in [desk, other] {
      #expect(try await Self.outline(page, device) == ["Thanks", "Thanks"], "both devices made the same copies")
      #expect(try await device.page(footer.root) == nil)
      #expect(try await device.workspace.read { try DeletedTemplates.load(in: $0) }.templates.isEmpty)
    }
  }
}
