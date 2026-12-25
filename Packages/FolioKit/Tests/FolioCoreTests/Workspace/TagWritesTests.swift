import Foundation
import Testing

@testable import FolioCore

@Suite("Tags", TestTimeLimit.standard)
struct TagWritesTests {
  private static func list(_ desk: TestDesk) async throws -> [String] {
    try await desk.workspace.read { try TagList.load(in: $0) }.items.map { "\($0.tag.name) \($0.pageCount)" }
  }

  @Test func shouldReuseATagWhateverItsLetterCaseAndAccents() async throws {
    let desk = try TestDesk()
    let tag = try await desk.tags.create("  #Caf\u{E9}\n noir ", color: .red)
    #expect(try await desk.tags.create("CAFE noir") == tag)
    #expect(try await desk.tags.create("Cafe\u{301} NOIR") == tag)
    #expect(try await Self.list(desk) == ["Caf\u{E9} noir 0"])
    #expect(await desk.refusal { try await desk.tags.create(" # ") } == .tagNameEmpty)
    #expect(await desk.refusal { try await desk.tags.create(String(repeating: "a", count: 101)) } == .tagNameLong)
  }

  @Test func shouldMakeOneTagOfTheSameNameOnTwoDevices() async throws {
    let (desk, other) = (try TestDesk(), try TestDesk(seed: 2))
    let page = try await desk.make("Page")
    try await desk.send(to: other)
    let (first, second) = (try await desk.tags.create("Work"), try await other.tags.create("work"))
    try await desk.tags.setTags([first], of: page)
    try await other.tags.setTags([second], of: page)
    try await desk.exchange(with: other)
    #expect(first == second)
    for device in [desk, other] { #expect(try await Self.list(device).map { $0.lowercased() } == ["work 1"]) }
  }

  @Test func shouldGiveARenamedTagsOldNameToANewOne() async throws {
    let desk = try TestDesk()
    let tag = try await desk.tags.create("Work")
    try await desk.tags.rename(tag, to: "Job")
    let second = try await desk.tags.create("Work")
    #expect(second != tag)
    #expect(await desk.refusal { try await desk.tags.rename(second, to: "JOB") } == .tagNameTaken)
    try await desk.tags.rename(second, to: "WORK")
    #expect(try await Self.list(desk) == ["Job 0", "WORK 0"])
    try await desk.tags.delete(second)
    try await desk.tags.delete(tag)
    #expect(try await desk.tags.create("Work", color: .blue) == tag, "a deleted tag's id is taken up again")
    #expect(await desk.refusal { try await desk.tags.setColor(.red, of: second) } == .absent)
  }

  @Test func shouldSetAPagesTagsInOrderAndCountLivePages() async throws {
    let desk = try TestDesk()
    let (page, other) = (try await desk.make("Page"), try await desk.make("Other"))
    let (a, b, c) = (try await desk.tags.create("a"), try await desk.tags.create("b"), try await desk.tags.create("c"))
    try await desk.tags.setTags([c, a, c, .new()], of: page)
    #expect(try await desk.header(page)?.tags.map(\.name) == ["c", "a"])
    try await desk.tags.add(a, to: [page, other, .new()])
    desk.advance(by: 3600)
    try await desk.tags.setTags([a, b], of: page)
    #expect(try await desk.header(page)?.tags.map(\.name) == ["a", "b"])
    #expect(try await Self.list(desk) == ["a 2", "b 1", "c 0"])
    #expect(try await desk.workspace.read { try TaggedPages.load(a, in: $0) }.pages.map(\.page.title) == ["Page", "Other"])
    try await desk.pages.trash([page])
    #expect(try await Self.list(desk) == ["a 1", "b 0", "c 0"])
    try await desk.tags.remove(a, from: [other])
    #expect(try await Self.list(desk) == ["a 0", "b 0", "c 0"])
  }

  @Test func shouldMergeTagsOnPagesAndInFilters() async throws {
    let desk = try TestDesk()
    let (page, both) = (try await desk.make("Page"), try await desk.make("Both"))
    let (old, new) = (try await desk.tags.create("todo"), try await desk.tags.create("to-do"))
    try await desk.tags.setTags([old], of: page)
    try await desk.tags.setTags([old, new], of: both)
    let view = try #require(try await desk.pages.createDatabase().view)
    try await desk.workspace.write { _, transaction in
      try ViewRecord.edit(view, in: &transaction) { view in
        view.filter = .all([.condition(FilterCondition(.tags, .contains, .tags([old, new]))), .any([.condition(FilterCondition(.tags, .contains, .tags([old])))])])
      }
    }
    try await desk.tags.merge(old, into: new)
    #expect(try await Self.list(desk) == ["to-do 2"])
    #expect(try await desk.workspace.read { try $0.view(view)?.filter?.conditions.map(\.operand) } == [.tags([new]), .tags([new])])
    #expect(await desk.refusal { try await desk.tags.merge(old, into: new) } == .absent)
    try await FolioReconcilerTests.expectEqualToRebuild(desk.workspace.store)
  }

  @Test func shouldOfferTagsWhileANameIsTyped() async throws {
    let desk = try TestDesk()
    for name in ["Homework", "work 10", "Work 2", "play"] { try await desk.tags.create(name) }
    let list = try await desk.workspace.read { try TagList.load(in: $0) }
    #expect(list.items.map(\.tag.name) == ["Homework", "play", "Work 2", "work 10"])
    #expect(list.matching("WORK").map(\.name) == ["Work 2", "work 10", "Homework"])
    #expect(list.tag(named: "PLAY")?.name == "play")
  }

  @Test func shouldBringADeletedTagBackToItsPages() async throws {
    let desk = try TestDesk()
    let (first, second) = (try await desk.make("first"), try await desk.make("second"))
    let tag = try await desk.tags.create("work", color: .blue)
    try await desk.tags.rename(tag, to: "Work at home")
    let other = try await desk.tags.create("play")
    try await desk.tags.setTags([tag, other], of: first)
    try await desk.tags.add(tag, to: [second])
    let deleted = try #require(try await desk.tags.delete(tag))
    #expect(deleted.pageCount == 2)
    #expect(try await desk.tags.delete(tag) == nil)
    #expect(try await desk.header(first)?.tags.map(\.name) == ["play"])
    try await desk.pages.trash([second])
    try await desk.pages.deleteForever([second])
    try await desk.tags.restore(deleted)
    #expect(try await desk.header(first)?.tags.map(\.id) == [tag, other], "the order is the one it was")
    #expect(try await desk.workspace.read { try $0.tag(tag) } == deleted.tag)
    #expect(try await desk.workspace.read { try $0.pageTags(with: tag) }.map(\.page) == [first])
    let again = try #require(try await desk.tags.delete(tag))
    try await desk.tags.create("WORK at home")
    #expect(await desk.refusal { try await desk.tags.restore(again) } == .tagNameTaken)
    try await FolioReconcilerTests.expectEqualToRebuild(desk.workspace.store)
  }

  @Test func shouldDeleteOnlyTagsThatNoPageHas() async throws {
    let desk = try TestDesk()
    let (live, trashed) = (try await desk.make("live"), try await desk.make("trashed"))
    var tags = [TagID]()
    for name in ["used", "in the trash", "unused", "gone"] { tags.append(try await desk.tags.create(name)) }
    try await desk.tags.setTags([tags[0]], of: live)
    try await desk.tags.setTags([tags[1]], of: trashed)
    try await desk.pages.trash([trashed])
    try await desk.tags.delete(tags[3])
    try await desk.tags.deleteUnused(tags)
    #expect(try await desk.workspace.read { try $0.tags() }.map(\.id).sorted() == [tags[0], tags[1]].sorted())
    try await FolioReconcilerTests.expectEqualToRebuild(desk.workspace.store)
  }
}
