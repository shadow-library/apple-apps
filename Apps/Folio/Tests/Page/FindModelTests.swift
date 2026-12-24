import FolioCore
import Foundation
import Testing

@testable import Folio

@Suite("Find in page", TestTimeLimit.standard)
@MainActor
struct FindModelTests {
  private static func open(_ words: String...) async throws -> (EditorBench, FindModel) {
    let bench = try await EditorBench(words.map { Block(.paragraph, RichText($0)) })
    try await bench.open()
    return (bench, FindModel(view: bench.view))
  }

  private static func look(for text: String, with find: FindModel, on bench: EditorBench) async throws {
    if !find.isShown { find.show(on: bench.model) }
    find.text = text
    try await bench.until { find.result?.text == text }
  }

  @Test func shouldMarkEveryMatchAndStartAtTheCaret() async throws {
    let (bench, find) = try await Self.open("one two one", "two", "one")
    let ids = bench.ids
    bench.model.select(.caret(ids[1], 0), in: bench.view, placing: false)
    try await Self.look(for: "one", with: find, on: bench)
    #expect(find.count == 3 && find.position == 3 && find.reveals == 1)
    #expect(bench.model.block(ids[0])?.matches(at: .text(ids[0]), in: bench.view).ranges == [0..<3, 8..<11])
    #expect(bench.model.block(ids[2])?.matches(at: .text(ids[2]), in: bench.view).current == 0..<3)
    #expect(bench.model.block(ids[0])?.matches(at: .text(ids[0]), in: UUID()).ranges.isEmpty == true, "another window marks nothing")
    find.next()
    #expect(find.position == 1 && bench.model.block(ids[2])?.matches(at: .text(ids[2]), in: bench.view).current == nil)
    find.previous()
    #expect(find.position == 3)
  }

  @Test func shouldLeaveTheCaretOnTheMatch() async throws {
    let (bench, find) = try await Self.open("one two", "two")
    let ids = bench.ids
    try await Self.look(for: "two", with: find, on: bench)
    find.close()
    #expect(!find.isShown && find.result == nil && bench.model.selection == .text(TextSelection(.text(ids[0]), 4..<7)))
    #expect(bench.model.block(ids[1])?.matches(at: .text(ids[1]), in: bench.view).ranges.isEmpty == true)
  }

  @Test func shouldLeaveTheSelectionAloneWhenThePageGoes() async throws {
    let (bench, find) = try await Self.open("one two")
    try await Self.look(for: "two", with: find, on: bench)
    let selection = bench.model.selection
    find.close(selectsMatch: false)
    #expect(!find.isShown && bench.model.selection == selection)
  }

  @Test func shouldLookForTheSelectedWords() async throws {
    let (bench, find) = try await Self.open("one two", "two")
    bench.model.select(.text(TextSelection(.text(bench.ids[0]), 4..<7)), in: bench.view, placing: false)
    find.show(on: bench.model)
    #expect(find.text == "two")
    try await bench.until { find.count == 2 }
    #expect(find.position == 1)
  }

  @Test func shouldReplaceOneAndGoOn() async throws {
    let (bench, find) = try await Self.open("one one", "one")
    try await Self.look(for: "one", with: find, on: bench)
    find.replacement = "one more"
    find.replace()
    let ids = bench.ids
    #expect(bench.shown(ids[0]) == "one more one" && find.position == 2 && find.count == 3)
    find.replace()
    #expect(bench.shown(ids[0]) == "one more one more" && find.position == 3)
  }

  @Test func shouldLeaveTheKeyboardInItsFieldWhenItReplaces() async throws {
    let (bench, find) = try await Self.open("one two one", "one")
    let ids = bench.ids
    bench.model.handle(.focused, at: .text(ids[0]), in: bench.view)
    bench.model.handle(.selected(7..<7), at: .text(ids[0]), in: bench.view)
    try await Self.look(for: "one", with: find, on: bench)
    bench.model.handle(.blurred, at: .text(ids[0]), in: bench.view)
    find.replacement = "1"
    find.replace()
    find.next()
    find.replace()
    #expect(bench.shown(ids[0]) == "1 two 1" && bench.model.selection == .caret(ids[0], 5), "after the same word")
    #expect(find.replaceAll() == 1)
    #expect(ids.allSatisfy { bench.model.block($0)?.caret == nil })
  }

  @Test func shouldReplaceAllAsOneStep() async throws {
    let (bench, find) = try await Self.open("one one", "ONE", "two")
    try await Self.look(for: "one", with: find, on: bench)
    find.replacement = "1"
    #expect(find.replaceAll() == 3 && find.count == 0 && find.current == nil)
    #expect(bench.ids.compactMap(bench.shown) == ["1 1", "1", "two"])
    bench.model.undo()
    #expect(bench.ids.compactMap(bench.shown) == ["one one", "ONE", "two"])
    find.options.matchesCase = true
    try await bench.until { find.count == 2 }
  }

  @Test func shouldFollowThePage() async throws {
    let (bench, find) = try await Self.open("one", "one")
    try await Self.look(for: "one", with: find, on: bench)
    find.next()
    bench.type("one one", in: bench.ids[0])
    find.pageChanged()
    try await bench.until { find.count == 3 }
    #expect(find.position == 3 && find.reveals == 2, "the owner stays at the match, and the page does not scroll")
  }

  @Test func shouldReplaceNothingOnALockedPage() async throws {
    let (bench, find) = try await Self.open("one")
    bench.model.setEditable(false)
    try await Self.look(for: "one", with: find, on: bench)
    #expect(!find.canReplace && !find.canReplaceAll && find.replaceAll() == 0)
  }
}
