import FolioCore
import Foundation
import Testing

@testable import Folio

/// One after the other, since the keys that wait for the next block are the same for all.
@Suite("Block text", TestTimeLimit.quick, .serialized)
@MainActor
struct BlockTextControllerTests {
  private let day = RichText.day("2026-03-09")

  @Test func shouldReportEachLetterWithTheCaretBehindIt() {
    let bench = TextBench()
    bench.type("Hi")
    #expect(bench.taken() == ["changed H 1-1", "changed Hi 2-2"])
    #expect(bench.controller.selection == 2..<2)
    #expect(!bench.controller.isBlank)
  }

  @Test func shouldReportOnlyWhereTheCaretWentWhenNothingWasTyped() {
    let bench = TextBench("Hello")
    bench.select(2..<4)
    bench.select(2..<4)
    #expect(bench.taken() == ["selected 2-4"])
  }

  @Test func shouldCountAMentionWithAllItsLetters() {
    let bench = TextBench("On " + day + " we go")
    bench.select(4..<4)
    #expect(bench.taken() == ["selected 13-13"])
    bench.surface.selectedUnits = 10..<10
    bench.type("!")
    #expect(bench.taken().last == "changed On 2026-03-09 we go! 20-20")
  }

  @Test func shouldTypeInTheStyleOfTheWordsBeforeTheCaret() {
    let bench = TextBench(RichText("Bold", InlineStyle(marks: .bold)) + " plain")
    bench.select(4..<4)
    bench.type("er")
    #expect(bench.text == RichText("Bolder", InlineStyle(marks: .bold)) + " plain")
  }

  @Test func shouldTypeInTheStyleAskedForAtTheCaret() {
    let bench = TextBench("One ")
    bench.select(4..<4)
    bench.controller.restyle(.toggle(.bold))
    #expect(bench.controller.selectionStyle.marks == .bold)
    bench.type("two")
    #expect(bench.text == "One " + RichText("two", InlineStyle(marks: .bold)))
    #expect(bench.taken().contains("restyle 4-4 marks 1"))
  }

  @Test func shouldClearFormattingOfSelectedWordsAndOfWhatIsTypedNext() {
    let bench = TextBench("One " + RichText("two", InlineStyle(marks: .bold, color: .red)))
    bench.select(0..<3)
    #expect(!bench.controller.selectionStyle.isFormatted)
    bench.select(0..<7)
    #expect(bench.controller.selectionStyle.isFormatted, "a part of the selection is enough")
    bench.controller.restyle(.clear)
    #expect(bench.taken().last == "restyle 0-7 clear")
    bench.select(7..<7)
    #expect(bench.controller.selectionStyle.isFormatted)
    bench.controller.restyle(.clear)
    #expect(!bench.controller.selectionStyle.isFormatted)
    bench.type("!")
    #expect(bench.text == "One " + RichText("two", InlineStyle(marks: .bold, color: .red)) + "!")
  }

  @Test func shouldForgetTheStyleAskedForWhenTheCaretMoves() {
    let bench = TextBench("One two")
    bench.select(7..<7)
    bench.controller.restyle(.toggle(.bold))
    bench.select(3..<3)
    bench.select(7..<7)
    bench.type("s")
    #expect(bench.text == "One twos")
  }

  @Test func shouldTypeAfterALinkOutsideOfIt() {
    let bench = TextBench(.link("site", "https://example.com"))
    bench.select(4..<4)
    bench.type("s")
    #expect(bench.text.link(at: 0..<4)?.range == 0..<4)
  }

  // The page's side

  @Test func shouldTakeUpAnotherTextWithTheCaretWhereItsWordsAre() {
    let bench = TextBench("world")
    bench.select(2..<2)
    bench.update { $0.text = "Hello world" }
    #expect(bench.surface.storage.string == "Hello world")
    #expect(bench.controller.selection == 8..<8)
    #expect(bench.surface.selectedUnits == 8..<8)
  }

  @Test func shouldNotTouchTheViewWhenNothingDiffers() {
    let bench = TextBench("Hello")
    let shown = bench.surface.timesShown
    bench.type(" you")
    bench.update { _ in }
    #expect(bench.surface.timesShown == shown)
  }

  @Test func shouldPutTheCaretWhereThePageAsksOnce() {
    let bench = TextBench("Hello", isFocused: false)
    bench.update { $0.focus = BlockTextFocus(place: .range(2..<3), token: 1) }
    #expect(bench.surface.hasKeyboard)
    #expect(bench.surface.selectedUnits == 2..<3)
    #expect(bench.taken() == ["focused", "placed"])
    bench.select(5..<5)
    bench.update { _ in }
    #expect(bench.surface.selectedUnits == 5..<5)
  }

  @Test func shouldArriveOnTheNearestLineAtTheSameDistance() {
    let bench = TextBench("0123456789abcdefghijklmno", isFocused: false)
    bench.update { $0.focus = BlockTextFocus(place: .lastLine(x: 30), token: 1) }
    #expect(bench.controller.selection == 23..<23)
    #expect(bench.taken() == ["focused", "selected 23-23", "placed"])
    bench.update { $0.focus = BlockTextFocus(place: .firstLine(x: 70), token: 2) }
    #expect(bench.controller.selection == 7..<7)
  }

  @Test func shouldTypeInTheStyleThePageAsksFor() {
    let bench = TextBench("Hello", isFocused: false)
    bench.update { $0.focus = BlockTextFocus(place: .range(5..<5), token: 1, typing: InlineStyle(marks: .italic)) }
    bench.type("!")
    #expect(bench.text == "Hello" + RichText("!", InlineStyle(marks: .italic)))
  }

  @Test func shouldKeepTheStyleAskedForWhenThePageAnswersAtTheSameCaret() {
    let bench = TextBench("Hello")
    bench.select(5..<5)
    bench.controller.restyle(.toggle(.bold))
    bench.update { $0.focus = BlockTextFocus(place: .range(5..<5), token: 1) }
    #expect(bench.controller.selectionStyle.marks == .bold)
    bench.update { $0.focus = BlockTextFocus(place: .range(5..<5), token: 2, typing: .plain) }
    #expect(bench.controller.selectionStyle.marks == [])
    bench.controller.restyle(.toggle(.bold))
    bench.update { $0.focus = BlockTextFocus(place: .range(2..<2), token: 3) }
    #expect(bench.controller.selectionStyle.marks == [])
  }

  // Input methods

  @Test func shouldKeepComposedWordsUntilThePageAnswers() async throws {
    let bench = TextBench("ab")
    bench.answers = false
    bench.surface.isComposing = true
    bench.surface.enter("ni", over: 2..<2)
    bench.surface.isComposing = false
    bench.surface.enter("\u{4F60}", over: 2..<4)
    // What follows the end of composing runs before the page's next update.
    for _ in 0..<5 { await Task.yield() }
    #expect(bench.text == "ab\u{4F60}")
    #expect(bench.surface.storage.string == "ab\u{4F60}")
  }

  @Test func shouldReportNothingWhileCharactersAreComposed() {
    let bench = TextBench("ab")
    bench.surface.isComposing = true
    bench.surface.enter("ni", over: 2..<2)
    bench.surface.enter("nihao", over: 2..<4)
    #expect(bench.taken() == ["composing true"])
    bench.update { $0.text = "xyz" }
    #expect(bench.surface.storage.string == "abnihao")
    #expect(!bench.press(.enter))
    bench.surface.isComposing = false
    bench.surface.enter("\u{4F60}\u{597D}", over: 2..<7)
    #expect(bench.taken().prefix(2) == ["changed ab\u{4F60}\u{597D} 4-4", "composing false"])
  }

  @Test func shouldTellWhatWasThereBeforeAChange() {
    let bench = TextBench("One")
    var before = [RichText]()
    bench.page = { event, _ in if case .changed(_, let old, _) = event { before.append(old) } }
    bench.select(3..<3)
    bench.surface.isComposing = true
    bench.surface.enter("s", over: 3..<3)
    bench.update { $0.text = "One from elsewhere" }
    bench.surface.isComposing = false
    bench.surface.enter("s!", over: 3..<4)
    bench.type("?")
    #expect(before == ["One", "Ones!"], "the page's text came while nothing here could show it")
  }

  @Test func shouldTakeComposedWordsBeforeTheAppStops() {
    let bench = TextBench("ab")
    bench.surface.isComposing = true
    bench.surface.enter("ni", over: 2..<2)
    #expect(bench.taken() == ["composing true"])
    Compositions.shared.endAll()
    #expect(bench.taken() == ["changed abni 4-4", "composing false"])
    Compositions.shared.endAll()
    #expect(bench.taken().isEmpty)
  }

  @Test func shouldTakeOnlyTheComposedWordsOfTheWindowThatGoes() {
    let (going, staying) = (TextBench("ab"), TextBench("cd"))
    for bench in [going, staying] {
      bench.surface.isComposing = true
      bench.surface.enter("ni", over: 2..<2)
    }
    #expect(going.taken() == ["composing true"] && staying.taken() == ["composing true"])
    Compositions.shared.endAll { $0 === going.surface }
    #expect(going.taken() == ["changed abni 4-4", "composing false"])
    #expect(staying.taken().isEmpty && staying.surface.isComposing)
    Compositions.shared.endAll()
    #expect(staying.taken() == ["changed cdni 4-4", "composing false"])
  }

  @Test func shouldSayThatTheKeyboardIsGoneWithItsView() {
    let bench = TextBench("One")
    bench.controller.detach(bench.surface)
    #expect(bench.taken() == ["blurred"])
  }

  // Keys

  @Test func shouldLeaveKeysInsideTheTextToTheView() {
    let bench = TextBench("0123456789abcdefghijklmno")
    bench.select(12..<12)
    #expect([.backspace, .deleteForward, .up, .down, .left, .right, .selectAll].allSatisfy { !bench.press($0) })
    #expect(bench.taken() == ["selected 12-12"])
  }

  @Test func shouldHandKeysAtTheEdgesToThePage() {
    let bench = TextBench("Hello")
    #expect(bench.press(.backspace))
    #expect(bench.press(.left))
    #expect(bench.press(.up))
    bench.select(5..<5)
    #expect(bench.press(.deleteForward))
    #expect(bench.press(.right))
    #expect(bench.press(.down))
    KeyHandoff.shared.finish(bench.controller)
    #expect(bench.press(.enter))
    KeyHandoff.shared.finish(bench.controller)
    #expect(bench.press(.tab))
    KeyHandoff.shared.finish(bench.controller)
    #expect(bench.press(.backtab))
    #expect(bench.press(.escape))
    #expect(
      bench.taken() == ["backspace", "backward", "up 0", "selected 5-5", "delete", "forward", "down 50", "returned 5-5", "tab", "backtab", "escape"])
    KeyHandoff.shared.finish(bench.controller)
  }

  @Test func shouldLeaveSelectedWordsToTheDeleteKey() {
    let bench = TextBench("Hello")
    bench.select(0..<5)
    #expect(!bench.press(.backspace))
    #expect(!bench.press(.deleteForward))
    #expect(!bench.press(.left))
    #expect(bench.press(.selectAll))
    #expect(bench.taken() == ["selected 0-5", "all"])
  }

  @Test func shouldTurnTheArrowsAroundInTextThatRunsLeft() {
    let bench = TextBench("\u{5E9}\u{5DC}\u{5D5}\u{5DD}")
    #expect(!bench.press(.left))
    #expect(bench.press(.right))
    #expect(bench.taken() == ["backward"])
    KeyHandoff.shared.finish(bench.controller)
  }

  @Test func shouldKeepTheEdgesOfAFieldInsideIt() {
    let bench = TextBench("Hello", role: .cell)
    #expect(bench.press(.backspace))
    #expect(bench.taken().isEmpty)
  }

  @Test func shouldBreakTheLineInsideTheText() {
    let bench = TextBench("Hello")
    bench.select(5..<5)
    #expect(bench.press(.softReturn))
    #expect(bench.taken().last == "changed Hello\n 6-6")
  }

  @Test func shouldIndentCodeAndNotItsBlock() {
    let bench = TextBench("a\nb", role: .code)
    #expect(bench.press(.tab))
    #expect(bench.text == "  a\nb")
    bench.select(0..<5)
    bench.press(.tab)
    #expect(bench.text == "    a\n  b")
    bench.press(.backtab)
    #expect(bench.text == "  a\nb")
    #expect(!bench.taken().contains("tab"))
  }

  // From one block to the next

  @Test func shouldCarryKeysOnToTheNextBlock() {
    let first = TextBench("One")
    let second = TextBench(isFocused: false)
    first.select(3..<3)
    first.press(.enter)
    first.type("Tw")
    #expect(first.text == "One")
    second.update { $0.focus = BlockTextFocus(place: .range(0..<0), token: 1) }
    #expect(second.text == "Tw")
    #expect(second.controller.selection == 2..<2)
    second.type("o")
    #expect(second.text == "Two")
  }

  @Test func shouldTakeAKeyBackThatNoOtherBlockTook() async throws {
    let bench = TextBench("One")
    bench.select(3..<3)
    bench.press(.escape)
    bench.press(.down)
    bench.type("s")
    #expect(bench.text == "One")
    let start = ContinuousClock.now
    while bench.text != "Ones", start.duration(to: .now) < .seconds(5) { try await Task.sleep(for: .milliseconds(20)) }
    #expect(bench.text == "Ones")
  }

  @Test func shouldKeepTheOrderOfKeysThroughSeveralBlocks() {
    let bench = TextBench("One")
    let next = TextBench(isFocused: false)
    let last = TextBench(isFocused: false)
    bench.select(3..<3)
    bench.press(.enter)
    bench.type("ab")
    bench.press(.backspace)
    bench.press(.enter)
    bench.type("c")
    next.update { $0.focus = BlockTextFocus(place: .range(0..<0), token: 1) }
    #expect(next.text == "a")
    #expect(next.taken().last == "returned 1-1")
    last.update { $0.focus = BlockTextFocus(place: .range(0..<0), token: 1) }
    #expect(last.text == "c")
  }

  @Test func shouldCarryKeysOnThroughTheCellsOfATable() {
    let bench = TextBench("One", role: .cell)
    let next = TextBench("Two", role: .cell, isFocused: false)
    let last = TextBench(role: .cell, isFocused: false)
    bench.press(.tab)
    bench.type("a")
    bench.press(.tab)
    bench.type("b")
    #expect(bench.text == "One" && bench.taken() == ["tab"])
    next.update { $0.focus = BlockTextFocus(place: .range(3..<3), token: 1) }
    #expect(next.text == "Twoa" && next.taken().last == "tab")
    last.update { $0.focus = BlockTextFocus(place: .range(0..<0), token: 1) }
    #expect(last.text == "b")
  }

  @Test(arguments: ["two", String(repeating: "word ", count: 20_000)])
  func shouldKeepKeysForTheTextAPasteMakes(_ words: String) async throws {
    let bench = TextBench("One ")
    let window = FolioWindowModel()
    bench.update { $0.window = window }
    bench.select(4..<4)
    _ = bench.taken()
    var contents = ClipboardContents()
    contents.items = PasteboardItems(text: words)
    bench.controller.paste(contents, isPlain: true)
    bench.type("x")
    let start = ContinuousClock.now
    while bench.events.isEmpty, start.duration(to: .now) < .seconds(5) { try await Task.sleep(for: .milliseconds(5)) }
    #expect(bench.events.count == 1 && bench.events[0].hasPrefix("paste ") && bench.text == "One ")
    let caret = 4 + words.utf16.count
    bench.update {
      $0.text = "One " + RichText(words)
      $0.focus = BlockTextFocus(place: .range(caret..<caret), token: 1)
    }
    #expect(bench.text == "One " + RichText(words + "x") && window.failure == nil)
  }

  @Test func shouldDropKeysWhoseTextIsGone() async throws {
    var bench: TextBench? = TextBench("One")
    bench?.press(.backspace)
    bench?.type("x")
    #expect(KeyHandoff.shared.waiting.count == 1)
    bench = nil
    let start = ContinuousClock.now
    while !KeyHandoff.shared.waiting.isEmpty, start.duration(to: .now) < .seconds(5) { try await Task.sleep(for: .milliseconds(20)) }
    #expect(KeyHandoff.shared.waiting.isEmpty)
  }

  @Test func shouldWaitForAShortcutBeforeTheNextLetter() {
    let bench = TextBench("#")
    bench.select(1..<1)
    bench.answers = false
    bench.type(" T")
    #expect(bench.taken() == ["selected 1-1", "changed #  2-2"])
    bench.update {
      $0.text = .empty
      $0.theme.style.role = .heading(1)
      $0.focus = BlockTextFocus(place: .range(0..<0), token: 1)
    }
    #expect(bench.text == "T")
    #expect(bench.controller.role == .heading(1))
  }

  // Menus

  @Test func shouldOpenAndSearchTheBlockMenu() throws {
    let bench = TextBench("See ")
    bench.select(4..<4)
    bench.type("/")
    let menu = try #require(bench.controller.menu)
    #expect(menu.sections.count > 1)
    bench.type("div")
    #expect(menu.highlighted?.id == "divider")
    #expect(menu.range == 4..<8)
    #expect(bench.press(.enter))
    #expect(bench.controller.menu == nil)
    #expect(bench.taken().last == "slash divider 4-8")
    bench.type("x")
    #expect(bench.text == "See /div", "what is typed next goes where the command puts the caret")
    KeyHandoff.shared.finish(bench.controller)
  }

  @Test func shouldStayClosedAfterEscapeUntilAnotherSlash() {
    let bench = TextBench()
    bench.type("/")
    #expect(bench.press(.escape))
    #expect(bench.controller.menu == nil)
    #expect(bench.taken().last == "escape")
    bench.type("d")
    #expect(bench.controller.menu == nil)
    bench.type(" /")
    #expect(bench.controller.menu != nil)
  }

  @Test func shouldOpenNoMenuForAnOldSlash() {
    let bench = TextBench("Say /div")
    bench.select(8..<8)
    #expect(bench.controller.menu == nil)
  }

  @Test func shouldCloseTheMenuWhenTheCaretLeaves() {
    let bench = TextBench("Say ")
    bench.select(4..<4)
    bench.type("/d")
    #expect(bench.controller.menu != nil)
    bench.select(1..<1)
    #expect(bench.controller.menu == nil)
  }

  @Test func shouldOfferNoBlocksInAField() {
    let bench = TextBench(role: .caption)
    bench.type("/")
    #expect(bench.controller.menu == nil)
    bench.type(" @")
    #expect(bench.controller.menu?.kind == .mention)
  }

  @Test func shouldOfferNothingInCode() {
    let bench = TextBench(role: .code)
    bench.type("a @ /")
    #expect(bench.controller.menu == nil)
  }

  @Test func shouldMentionADayThatWasTyped() throws {
    let bench = TextBench()
    bench.type("@tom")
    let menu = try #require(bench.controller.menu)
    #expect(menu.highlighted?.id == "date.tomorrow")
    bench.press(.enter)
    #expect(bench.taken().last?.hasPrefix("mention ") == true)
    bench.type("!")
    #expect(bench.text == "@tom" && bench.taken().isEmpty, "the sign goes behind the day, once that is there")
    bench.update {
      $0.text = day
      $0.focus = BlockTextFocus(place: .range(10..<10), token: 1)
    }
    #expect(bench.text == day + "!")
  }

  @Test func shouldLeaveReturnAloneWhenAnAtSignIsJustASign() {
    let bench = TextBench()
    bench.type("@zzqq")
    #expect(bench.press(.enter))
    #expect(bench.taken().last == "returned 5-5")
    KeyHandoff.shared.finish(bench.controller)
  }

  @Test func shouldAskForAPageTheWayAnAtSignDoes() throws {
    let bench = TextBench()
    bench.type("See/")
    bench.controller.closeMenu()
    bench.type(" /mention")
    let menu = try #require(bench.controller.menu)
    let item = try #require(menu.sections.flatMap(\.items).first { $0.id == "mention_page" })
    bench.controller.choose(item)
    #expect(bench.text == "See/ @")
    #expect(bench.controller.menu?.kind == .mention)
  }

  // Links

  @Test func shouldEditTheWholeLinkTheCaretIsIn() {
    let bench = TextBench("See " + .link("site", "https://example.com") + " now")
    bench.select(6..<6)
    bench.controller.openLinkEditor()
    #expect(bench.controller.dialog == .link(LinkDraft(range: 4..<8, title: "site", address: "https://example.com", isLinked: true)))
  }

  @Test func shouldLinkSelectedWordsWithoutChangingThem() {
    let bench = TextBench("See this")
    bench.select(4..<8)
    bench.controller.openLinkEditor()
    guard case .link(let draft) = bench.controller.dialog else { return #expect(Bool(false)) }
    #expect(draft == LinkDraft(range: 4..<8, title: "this", address: "", isLinked: false))
    _ = bench.taken()
    bench.controller.apply(draft, address: "example.com", title: "this")
    #expect(bench.taken().last == "restyle 4-8 link https://example.com")
  }

  @Test func shouldPutInALinkWithItsOwnWords() {
    let bench = TextBench("See ")
    bench.select(4..<4)
    let draft = LinkDraft(range: 4..<4, title: "", address: "", isLinked: false)
    bench.controller.apply(draft, address: " example.com ", title: "")
    #expect(bench.text == "See " + .link("example.com", "https://example.com"))
    bench.controller.apply(LinkDraft(range: 4..<15, title: "example.com", address: "https://example.com", isLinked: true), address: "https://example.org", title: "Site")
    #expect(bench.text == "See " + .link("Site", "https://example.org"))
  }

  @Test func shouldTurnAMentionIntoItsWords() {
    let bench = TextBench("On " + day)
    bench.controller.unlink(3..<13)
    #expect(bench.text == "On 2026-03-09")
    #expect(bench.text.spans.count == 1)
  }

  @Test func shouldTakeALinkAwayAndKeepItsWords() {
    let bench = TextBench(.link("site", "https://example.com"))
    bench.controller.unlink(0..<4)
    #expect(bench.taken() == ["selected 0-4", "restyle 0-4 no link"])
  }

  @Test func shouldShowTheAddressBeforeLeavingTheApp() {
    let bench = TextBench(.link("site", "https://example.com"), isEditable: false)
    bench.controller.follow(.url("https://example.com/a?b=c"), at: 0..<4)
    #expect(bench.controller.dialog?.url?.absoluteString == "https://example.com/a?b=c")
    bench.controller.dialog = nil
    bench.controller.follow(.url("shortcuts://run"), at: 0..<4)
    #expect(bench.controller.dialog == nil)
    #expect(bench.taken().isEmpty)
  }

  @Test func shouldChangeOrRemoveADate() throws {
    let bench = TextBench("On " + day + ".")
    let draft = DateDraft(range: 3..<13, words: "2026-03-09", value: DateValue(try #require(CivilDate("2026-03-09"))))
    bench.controller.apply(draft, DateValue(try #require(CivilDate("2026-04-01"))))
    #expect(bench.taken().contains { $0.hasPrefix("mention ") && $0.hasSuffix(" 3-13") })
    bench.controller.apply(draft, nil)
    #expect(bench.text == "On .")
  }

  @Test func shouldWriteOverNothingThatChangedBehindADialog() throws {
    let bench = TextBench("See this")
    bench.select(4..<8)
    bench.controller.openLinkEditor()
    guard case .link(let draft) = bench.controller.dialog else { return #expect(Bool(false)) }
    bench.update { $0.text = "Look at these notes" }
    bench.controller.apply(draft, address: "example.com", title: "this")
    #expect(bench.text.plain.count == "Look at these notes".count + 4)
    #expect(bench.text.spans.contains { $0.text == "this" && $0.style.target == .url("https://example.com") })
    bench.controller.apply(DateDraft(range: 0..<4, words: "2026-03-09", value: DateValue(try #require(CivilDate("2026-03-09")))), nil)
    #expect(bench.text.plain.hasPrefix("Look"))
  }

  @Test func shouldNotLetGoOfTheViewThatTookOver() {
    let bench = TextBench("One")
    let next = BenchSurface()
    next.controller = bench.controller
    bench.controller.attach(next, bench.input)
    bench.controller.detach(bench.surface)
    #expect(bench.controller.surface === next)
    bench.controller.detach(next)
    #expect(bench.controller.surface == nil)
  }

  @Test func shouldShowOneDialogAfterAnother() throws {
    let bench = TextBench(.link("site", "https://example.com"))
    let url = try #require(URL(string: "https://example.com"))
    bench.controller.openLinkEditor()
    bench.controller.leaveDialog(for: .open(url))
    #expect(bench.controller.dialog == nil)
    bench.controller.dialogClosed()
    #expect(bench.controller.dialog == .open(url))
  }

  // Reading

  @Test func shouldChangeNothingInTextThatIsOnlyRead() {
    let bench = TextBench("Hello", isEditable: false)
    bench.controller.restyle(.toggle(.bold))
    bench.controller.replace(0..<5, with: "Bye")
    bench.controller.openLinkEditor()
    #expect(!bench.press(.enter))
    #expect(bench.text == "Hello")
    #expect(bench.controller.dialog == nil)
    #expect(bench.taken().isEmpty)
  }

  @Test func shouldOfferLinksAndMentionsToVoiceOver() {
    let bench = TextBench("On " + day + " see " + .link("site", "https://example.com") + .link("app", "shortcuts://run"))
    #expect(bench.controller.spokenActions.count == 2)
    #expect(bench.controller.item(at: 3)?.range == 3..<13)
    #expect(bench.controller.item(at: 4) == nil)
  }
}
