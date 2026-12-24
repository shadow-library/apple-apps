import Foundation
import Testing

@testable import FolioCore

@Suite("Linking mentions", TestTimeLimit.standard)
struct MentionWritesTests {
  @Test func shouldLinkWordsThatNameAPageAndTakeThemBack() async throws {
    let desk = try TestDesk()
    let target = try await desk.addPage("Red Panda")
    let line = Block(.paragraph, RichText([InlineSpan("A red panda, "), InlineSpan("another Red Panda", InlineStyle(marks: .bold)), InlineSpan(" and red pandas")]))
    let other = Block(.paragraph, "Red Panda")
    let source = try await desk.addPage("Source", [BlockBranch(line), BlockBranch(other)])
    let writes = MentionWrites(desk.workspace)
    let linked = try await writes.link(target, in: [line.id], of: source)
    #expect(linked.count == 2)
    let after = try await desk.blocks(of: source)
    #expect(after[line.id]?.text.plain == line.text.plain)
    #expect(after[line.id]?.text.spans.filter { $0.style.target == .page(target) }.map(\.text) == ["red panda", "Red Panda"])
    #expect(after[line.id]?.text.spans.first { $0.text == "Red Panda" }?.style.marks == .bold)
    #expect(after[other.id]?.text.targets.isEmpty == true)
    let groups = try await desk.workspace.read { try Backlinks.unlinkedMentions(of: target, in: $0) }
    #expect(groups.flatMap(\.links).map(\.place) == [.block(other.id)])
    try await writes.undo(linked)
    #expect(try await desk.blocks(of: source)[line.id]?.text == line.text)
  }

  @Test func shouldLeaveLinksCodeAndLockedPagesAlone() async throws {
    let desk = try TestDesk()
    let target = try await desk.addPage("Panda")
    let link = Block(.paragraph, RichText("Panda", InlineStyle(target: .url("https://example.com"))))
    let code = Block(.code, "Panda")
    let picture = Block(.image, attributes: .captioned("A Panda"))
    let source = try await desk.addPage("Source", [link, code, picture].map { BlockBranch($0) })
    let writes = MentionWrites(desk.workspace)
    let linked = try await writes.link(target, in: [link.id, code.id, picture.id], of: source)
    #expect(linked.count == 1)
    let after = try await desk.blocks(of: source)
    #expect(after[link.id]?.text == link.text && after[code.id]?.text == code.text)
    #expect(after[picture.id]?.attributes.caption.targets == [.page(target)])
    try await PageWrites(desk.workspace).setLocked(true, source)
    await #expect(throws: FolioError.self) { try await writes.undo(linked) }
    #expect(try await desk.blocks(of: source)[picture.id]?.attributes.caption.targets == [.page(target)])
  }

  @Test func shouldKeepWhatWasWrittenAfterTheLink() async throws {
    let desk = try TestDesk()
    let target = try await desk.addPage("Panda")
    let line = Block(.paragraph, "The Panda")
    let source = try await desk.addPage("Source", [BlockBranch(line)])
    let writes = MentionWrites(desk.workspace)
    let linked = try await writes.link(target, in: [line.id], of: source)
    try await desk.edit(source) { $0.update(line.id) { $0.text = "Something else" } }
    try await writes.undo(linked)
    #expect(try await desk.blocks(of: source)[line.id]?.text == "Something else")
    #expect(try await writes.link(target, in: [line.id], of: source).count == 0)
  }
}

extension BlockAttributes {
  fileprivate static func captioned(_ caption: RichText) -> BlockAttributes {
    var attributes = BlockAttributes()
    attributes.caption = caption
    return attributes
  }
}
