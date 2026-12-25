import FolioCore
import Foundation
import Observation
import ShadowAppShell
import Synchronization
import Testing

@testable import Folio

@Suite("Page editor", TestTimeLimit.quick)
@MainActor
struct PageEditorModelTests {
  private let first = Block(.paragraph, "One")
  private let second = Block(.paragraph, "Two")

  @Test func shouldShowThePageOnceItIsRead() async throws {
    let bench = try await EditorBench([first, second])
    try await bench.open()
    #expect(bench.model.phase == .ready)
    #expect(bench.ids == [first.id, second.id])
    #expect(bench.shown(first.id) == "One")
    #expect(!bench.unsaved.hasWork)
  }

  @Test func shouldSaveByItselfSoonAfterTyping() async throws {
    let bench = try await EditorBench([first, second])
    try await bench.open()
    bench.type("One more", in: first.id)
    #expect(bench.shown(first.id) == "One more")
    #expect(bench.unsaved.hasWork)
    try await bench.until { try await bench.stored() == ["One more", "Two"] }
    try await bench.until { !bench.unsaved.hasWork }
    #expect(bench.model.saveState == .saved)
  }

  @Test func shouldSaveEverythingWhenAskedTo() async throws {
    let bench = try await EditorBench([first, second])
    try await bench.open()
    bench.type("One more", in: first.id)
    bench.model.saveNow()
    bench.type("One more word", in: first.id)
    await bench.unsaved.flushAll()
    let stored = try await bench.stored()
    #expect(stored == ["One more word", "Two"])
    #expect(!bench.unsaved.hasWork)
  }

  @Test func shouldKeepWhatIsTypedWhenThePageChangesElsewhere() async throws {
    let bench = try await EditorBench([first, second])
    try await bench.open()
    bench.type("Mine", in: first.id)
    try await bench.elsewhere { $0.replaceText(at: TextSelection(.text(second.id), 0..<3), with: "Theirs") }
    try await bench.until { bench.shown(second.id) == "Theirs" }
    #expect(bench.shown(first.id) == "Mine")
    await bench.model.flush()
    let stored = try await bench.stored()
    #expect(stored == ["Mine", "Theirs"])
  }

  @Test func shouldTakeUpNothingWhileCharactersAreComposed() async throws {
    let bench = try await EditorBench([first, second])
    try await bench.open()
    bench.model.handle(.composing(true), at: .text(first.id), in: bench.view)
    try await bench.elsewhere { $0.replaceText(at: TextSelection(.text(second.id), 0..<3), with: "Theirs") }
    try await Task.sleep(for: .milliseconds(300))
    #expect(bench.shown(second.id) == "Two")
    bench.model.handle(.composing(false), at: .text(first.id), in: bench.view)
    #expect(bench.shown(second.id) == "Theirs")
  }

  @Test func shouldKeepWhatCameFromElsewhereUnderWordsThatNeverSawIt() async throws {
    let bench = try await EditorBench([first, second])
    try await bench.open()
    try await bench.elsewhere { $0.replaceText(at: TextSelection(.text(first.id), 0..<3), with: "Theirs") }
    try await bench.until { bench.shown(first.id) == "Theirs" }
    bench.model.handle(.changed("One more", from: "One", selection: 8..<8), at: .text(first.id), in: bench.view)
    await bench.model.flush()
    let page = bench.page
    #expect(try await bench.stored() == ["One more", "Two"])
    #expect(try await bench.workspace.read { reads in try reads.conflicts(on: page) }.map(\.text.plain) == ["Theirs"])
  }

  // The keyboard and the windows

  @Test func shouldLeaveTheKeyboardAwayWhenAToDoIsTicked() async throws {
    let todo = Block(.todo, "Three")
    let bench = try await EditorBench([first, todo])
    try await bench.open()
    bench.model.handle(.focused, at: .text(first.id), in: bench.view)
    bench.model.handle(.selected(1..<1), at: .text(first.id), in: bench.view)
    bench.model.handle(.blurred, at: .text(first.id), in: bench.view)
    bench.model.perform { $0.toggleCheck([todo.id]) }
    #expect(bench.model.block(todo.id)?.block.isChecked == true && bench.model.block(first.id)?.caret == nil)
    bench.model.perform(caret: .enters) { $0.toggleCheck([todo.id]) }
    #expect(bench.model.block(first.id)?.caret?.focus.place == .range(1..<1), "a command that asks for words gets the keyboard")
  }

  @Test func shouldKeepTheCaretInTheWindowThatHasIt() async throws {
    let bench = try await EditorBench([first, second])
    let other = UUID()
    try await bench.open()
    for (view, id) in [(bench.view, first.id), (other, second.id)] {
      bench.model.handle(.focused, at: .text(id), in: view)
      bench.model.handle(.selected(3..<3), at: .text(id), in: view)
    }
    // Its text has the keyboard still, so nothing but the key itself says that its window is in front again.
    bench.model.handle(.returned(3..<3), at: .text(first.id), in: bench.view)
    let made = bench.ids[1]
    #expect(bench.model.block(made)?.caret?.view == bench.view)
  }

  @Test func shouldActOnWhatIsSelectedInTheWindowInFront() async throws {
    let bench = try await EditorBench([first, second])
    let (other, third) = (UUID(), UUID())
    try await bench.open()
    bench.model.handle(.selected(1..<3), at: .text(first.id), in: bench.view)
    bench.model.handle(.selected(0..<1), at: .text(second.id), in: other)
    bench.model.handle(.changed("Now Two", from: "Two", selection: 4..<5), at: .text(second.id), in: other)
    bench.model.perform { $0.replaceText(at: TextSelection(.text(first.id), 0..<0), with: "No ") }
    bench.model.activate(bench.view)
    #expect(bench.model.selection == .text(TextSelection(.text(first.id), 4..<6)), "the same words")
    let commands = EditorCommands()
    commands.target(for: bench.model, in: bench.view).perform(.bold)
    #expect(bench.model.editor.tree[first.id]?.text == "No O" + RichText("ne", InlineStyle(marks: .bold)))
    bench.model.activate(third)
    #expect(bench.model.selection == .none)
    commands.target(for: bench.model, in: third).perform(.bold)
    #expect(bench.model.editor.tree[second.id]?.text == "Now Two")
  }

  @Test func shouldSelectNothingInsideWhatWasFoldedMeanwhile() async throws {
    let bench = try await EditorBench([first])
    let (toggle, inner) = (Block(.toggle, "More"), Block(.paragraph, "Inside"))
    try await bench.elsewhere { $0.insert([BlockBranch(toggle, [BlockBranch(inner)])], at: BlockPosition(index: 1)) }
    try await bench.open()
    bench.model.handle(.selected(2..<2), at: .text(inner.id), in: bench.view)
    bench.model.activate(UUID())
    bench.model.setFolded(true, toggle.id)
    bench.model.activate(bench.view)
    #expect(bench.model.selection == .none && bench.model.folded == [toggle.id])
  }

  @Test func shouldLeaveOtherLinesAloneWhileTyping() async throws {
    let bench = try await EditorBench([first, second])
    try await bench.open()
    let other = try #require(bench.model.block(second.id))
    let changes = Counter()
    withObservationTracking {
      _ = (other.block, other.isSelected, other.caret, bench.model.rows, bench.model.structure)
    } onChange: {
      changes.add()
    }
    bench.type("One more", in: first.id)
    #expect(changes.count == 0)
    #expect(bench.model.revision > 0)
  }

  @Test func shouldTurnATypedShortcutIntoItsBlock() async throws {
    let bench = try await EditorBench([Block(.paragraph, "#")])
    try await bench.open()
    let id = try #require(bench.ids.first)
    bench.type("# ", in: id, typed: true)
    #expect(bench.model.block(id)?.block.type == .known(.heading1))
    #expect(bench.shown(id)?.isEmpty == true)
    bench.model.undo()
    #expect(bench.shown(id) == "# ")
  }

  @Test func shouldSplitAndJoinLines() async throws {
    let bench = try await EditorBench([first])
    try await bench.open()
    bench.model.handle(.returned(1..<1), at: .text(first.id), in: bench.view)
    #expect(bench.ids.compactMap(bench.shown) == ["O", "ne"])
    let made = try #require(bench.ids.last)
    #expect(bench.model.block(made)?.caret?.place == .text(made))
    #expect(bench.model.block(made)?.caret?.view == nil || bench.model.block(made)?.caret?.view == bench.view)
    bench.model.handle(.backspaceAtStart, at: .text(made), in: bench.view)
    #expect(bench.ids.compactMap(bench.shown) == ["One"])
    #expect(bench.model.selection == .caret(first.id, 1))
  }

  @Test func shouldCarryTheCaretToTheNextLine() async throws {
    let bench = try await EditorBench([first, second])
    try await bench.open()
    bench.model.handle(.selected(1..<1), at: .text(first.id), in: bench.view)
    #expect(bench.model.block(first.id)?.caret == nil)
    bench.model.handle(.leaveDown(x: 40), at: .text(first.id), in: bench.view)
    let asked = try #require(bench.model.block(second.id)?.caret)
    #expect(asked.focus.place == .firstLine(x: 40))
    #expect(asked.view == bench.view)
    bench.model.handle(.leaveUp(x: 40), at: .text(second.id), in: bench.view)
    #expect(bench.model.block(second.id)?.caret == nil)
    #expect(bench.model.block(first.id)?.caret?.focus.place == .lastLine(x: 40))
  }

  @Test func shouldForgetACaretRequestOnceItIsAnswered() async throws {
    let bench = try await EditorBench([first, second])
    try await bench.open()
    bench.model.handle(.selected(1..<1), at: .text(first.id), in: bench.view)
    bench.model.handle(.leaveDown(x: 40), at: .text(first.id), in: bench.view)
    let asked = try #require(bench.model.block(second.id)?.caret)
    bench.model.handle(.placed(asked.focus.token - 1), at: .text(second.id), in: bench.view)
    #expect(bench.model.block(second.id)?.caret == asked)
    bench.model.handle(.placed(asked.focus.token), at: .text(second.id), in: bench.view)
    #expect(bench.model.block(second.id)?.caret == nil)
  }

  @Test func shouldLetTheTextAskForALinkAndADate() async throws {
    let bench = try await EditorBench([first, second])
    try await bench.open()
    bench.model.handle(.selected(0..<2), at: .text(first.id), in: bench.view)
    bench.model.run(.link)
    #expect(bench.model.block(first.id)?.caret?.focus.place == .dialog(.link, 0..<2))
    bench.model.run(.insertDate)
    #expect(bench.model.block(first.id)?.caret?.focus.place == .dialog(.date, 0..<2))
    #expect(bench.model.request == nil)
  }

  @Test func shouldTellTheTextWhatIsTypedNext() async throws {
    let bench = try await EditorBench([first, second])
    try await bench.open()
    bench.model.handle(.focused, at: .text(first.id), in: bench.view)
    bench.model.handle(.selected(3..<3), at: .text(first.id), in: bench.view)
    bench.model.run(.bold)
    #expect(bench.model.block(first.id)?.caret?.focus.typing?.marks == .bold)
  }

  @Test func shouldClearFormattingFromTheTextAndFromTheMenu() async throws {
    let bold = Block(.heading2, RichText("Bold", InlineStyle(marks: .bold, color: .red)))
    let mixed = Block(.paragraph, "See " + RichText("this", InlineStyle(marks: .code, highlight: .green, target: .url("https://example.com"))))
    let bench = try await EditorBench([bold, mixed])
    try await bench.open()
    let (model, commands) = (bench.model, EditorCommands())
    func text(_ block: Block) -> RichText? { model.editor.tree[block.id]?.text }
    func canClear() -> Bool {
      commands.refresh(from: model)
      return commands.target(for: model, in: bench.view).canPerform(.clearFormatting)
    }

    model.handle(.restyle(0..<2, .clear), at: .text(bold.id), in: bench.view)
    #expect(text(bold) == "Bo" + RichText("ld", InlineStyle(marks: .bold, color: .red)) && !canClear())
    model.undo()
    #expect(text(bold) == bold.text && canClear())

    model.select(.blocks([bold.id, mixed.id]), in: bench.view)
    #expect(canClear())
    commands.target(for: model, in: bench.view).perform(.clearFormatting)
    #expect(text(bold) == "Bold" && text(mixed) == "See " + RichText("this", InlineStyle(target: .url("https://example.com"))) && !canClear())
    #expect(model.editor.tree[bold.id]?.type == .known(.heading2) && model.selection == .blocks([bold.id, mixed.id]))
    model.undo()
    #expect(text(bold) == bold.text && text(mixed) == mixed.text, "both blocks at once")

    model.handle(.focused, at: .text(bold.id), in: bench.view)
    model.handle(.selected(4..<4), at: .text(bold.id), in: bench.view)
    #expect(canClear())
    model.run(.clearFormatting)
    #expect(model.block(bold.id)?.caret?.focus.typing == .plain && !canClear() && text(bold) == bold.text)
  }

  @Test func shouldHandTheCaretToTheTitleAtTheTop() async throws {
    let bench = try await EditorBench([Block(.paragraph, "One"), Block(.divider), Block(.paragraph, "Two")])
    try await bench.open()
    let ids = bench.ids
    bench.model.handle(.leaveUp(x: 4), at: .text(ids[2]), in: bench.view)
    #expect(bench.model.topExit == nil && bench.model.selection == .blocks([ids[1]]))
    bench.model.handle(.leaveUp(x: 4), at: .text(ids[0]), in: bench.view)
    let first = try #require(bench.model.topExit)
    #expect(first.view == bench.view)
    bench.model.handle(.backspaceAtStart, at: .text(ids[0]), in: bench.view)
    #expect(bench.model.topExit != first && bench.ids == ids)
  }

  @Test func shouldOpenWhatIsFoldedAroundABlock() async throws {
    let bench = try await EditorBench([Block(.paragraph, "One")])
    let (toggle, inner) = (Block(.toggle, "More"), Block(.paragraph, "Inside"))
    try await bench.elsewhere { $0.insert([BlockBranch(toggle, [BlockBranch(inner)])], at: BlockPosition(index: 1)) }
    try await bench.open()
    bench.model.setFolded(true, toggle.id)
    #expect(!bench.ids.contains(inner.id))
    #expect(bench.model.reveal(inner.id) == inner.id && bench.ids.contains(inner.id) && bench.model.folded.isEmpty)
    #expect(bench.model.reveal(.new()) == nil)
    let table = BlockBranch(Block(.table), [BlockBranch(Block(.tableRow))])
    bench.model.perform { $0.insert([table], at: BlockPosition(index: 0)) }
    let row = try #require(bench.model.editor.tree.children(of: bench.ids[0]).first)
    #expect(bench.model.line(of: row) == bench.ids[0], "a table is one line of the page")
  }

  @Test func shouldSelectBlocksWithEscapeAndShift() async throws {
    let bench = try await EditorBench([first, second])
    try await bench.open()
    bench.model.handle(.selected(1..<1), at: .text(first.id), in: bench.view)
    bench.model.handle(.escape, at: .text(first.id), in: bench.view)
    #expect(bench.model.selection == .blocks([first.id]))
    #expect(bench.model.block(first.id)?.isSelected == true)
    bench.model.selectBlocks(from: first.id, to: second.id)
    #expect(bench.model.block(second.id)?.isSelected == true)
    bench.model.select(.caret(second.id, 0))
    #expect(bench.model.block(first.id)?.isSelected == false)
    #expect(bench.model.block(second.id)?.isSelected == false)
  }

  @Test func shouldPasteWordsAndAddresses() async throws {
    let bench = try await EditorBench([first, second])
    try await bench.open()
    bench.model.select(.text(TextSelection(.text(first.id), 0..<3)))
    let address = try #require(URL(string: "https://example.com/a"))
    bench.model.paste(.url(address))
    #expect(bench.shown(first.id) == "One")
    #expect(bench.model.editor.tree[first.id]?.text.spans.first?.style.target == .url("https://example.com/a"))
    bench.model.select(.caret(second.id, 3))
    bench.model.paste(.plain("a\n\nb"))
    #expect(bench.ids.compactMap(bench.shown) == ["One", "Two", "a", "b"])
  }

  @Test func shouldAskForWhatACommandNeeds() async throws {
    let bench = try await EditorBench([Block(.paragraph, "/image")])
    try await bench.open()
    let id = try #require(bench.ids.first)
    bench.model.handle(.selected(6..<6), at: .text(id), in: bench.view)
    let command = try #require(SlashCommand.all.first { $0.action == .ask(.image) })
    bench.model.handle(.slash(command.id, trigger: 0..<6), at: .text(id), in: bench.view)
    #expect(bench.model.request == .need(.image))
    #expect(bench.shown(id)?.isEmpty == true)
  }

  @Test func shouldKeepWhatWasTypedBeforeThePageWasLocked() async throws {
    let bench = try await EditorBench([first])
    try await bench.open()
    bench.type("Typed", in: first.id)
    bench.model.setEditable(false)
    bench.type("Refused", in: first.id)
    #expect(!bench.model.perform { $0.delete([first.id]) })
    try await bench.until { try await bench.stored() == ["Typed"] }
  }

  @Test func shouldKeepAVersionFromBeforeTheFirstEdit() async throws {
    let bench = try await EditorBench([first])
    try await bench.open()
    bench.type("Changed", in: first.id)
    await bench.model.flush()
    let (workspace, page) = (bench.workspace, bench.page)
    let versions = try await workspace.read { reads in try VersionList.load(page, in: reads).versions }
    let kept = try #require(versions.first)
    let detail = try await VersionWrites(workspace).detail(kept.id)
    let before = detail.snapshot.blocks
    #expect(versions.count == 1)
    #expect(before.rows().compactMap { before[$0.id]?.text.plain } == ["One"])
  }

  @Test func shouldSayThatThePageIsGone() async throws {
    let bench = try await EditorBench([first])
    let writes = PageWrites(bench.workspace)
    try await writes.trash([bench.page])
    try await writes.deleteForever([bench.page])
    try await bench.open()
    #expect(bench.model.phase == .gone)
  }
}

nonisolated private final class Counter: Sendable {
  private let value = Mutex(0)

  var count: Int { value.withLock { $0 } }
  func add() { value.withLock { $0 += 1 } }
}
