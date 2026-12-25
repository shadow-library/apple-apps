import Foundation
import Testing

@testable import FolioCore

@Suite("Shortcuts, menus and formatting", TestTimeLimit.quick)
struct ShortcutTests {
  @Test(arguments: [
    ("# ", "h1"), ("## ", "h2"), ("### ", "h3"), ("- ", "b"), ("* ", "b"), ("+ ", "b"), ("1. ", "n"), ("[] ", "todo"), ("[ ] ", "todo"), ("[x] ", "done"), ("> ", "toggle"),
    ("\" ", "quote"), ("! ", "callout"), ("``` ", "code"), ("```swift ", "code"), ("- [ ] ", "todo"), ("#### ", "p #### "), ("2. ", "p 2. "), ("a # ", "p a # "),
  ])
  func shouldTurnALineByItsFirstCharacters(_ typed: String, _ expected: String) {
    var editor = EditorState(sketch: "p")
    editor.focusEnd()
    editor.type(typed, shortcuts: true)
    #expect(editor.sketch == expected)
  }

  @Test func shouldGiveBackTheLiteralCharacters() {
    var editor = EditorState(sketch: "p words")
    let id = editor.id("words")
    editor.caret("words")
    editor.type("# ", shortcuts: true)
    #expect(editor.sketch == "h1 words" && editor.selection == .caret(id, 0))
    #expect(editor.undo() == .caret(id, 2))
    #expect(editor.sketch == "p # words")
    editor.undo()
    #expect(editor.sketch == "p words")
  }

  @Test func shouldPutADividerBeforeTheLine() {
    var editor = EditorState(sketch: "p rest")
    let id = editor.id("rest")
    editor.caret("rest")
    editor.type("---", shortcuts: true)
    #expect(editor.sketch == "divider\np rest" && editor.selection == .caret(id, 0))
    editor.undo()
    #expect(editor.sketch == "p ---rest")
  }

  @Test func shouldKeepTheLanguageOfCode() {
    var editor = EditorState(sketch: "p")
    editor.focusEnd()
    editor.type("```Swift ", shortcuts: true)
    #expect(editor.tree[editor.tree.roots[0]]?.attributes.language == "swift")
  }

  @Test(arguments: [
    ("**bold**", "bold", TextMarks.bold), ("*it*", "it", TextMarks.italic), ("_it_", "it", TextMarks.italic), ("~~no~~", "no", TextMarks.strikethrough),
    ("`let`", "let", TextMarks.code), ("***both***", "both", TextMarks([.bold, .italic])), ("**a b\u{1F680}**", "a b\u{1F680}", TextMarks.bold),
  ])
  func shouldStyleWordsBetweenSigns(_ typed: String, _ words: String, _ marks: TextMarks) {
    var editor = EditorState(sketch: "p see ")
    let id = editor.tree.roots[0]
    editor.select(.caret(id, 4))
    editor.type(typed, shortcuts: true)
    #expect(editor.tree[id]?.text == RichText([InlineSpan("see "), InlineSpan(words, InlineStyle(marks: marks))]))
    editor.type("!", shortcuts: true)
    #expect(editor.tree[id]?.text.spans.last == InlineSpan("!"), "what follows is plain")
    editor.undo()
    editor.undo()
    #expect(editor.sketch == "p see " + typed)
    #expect(editor.selection == .caret(id, 4 + typed.utf16.count))
  }

  @Test(arguments: [
    "2*3*", "a**b**", "* a*", "*a *", "snake_case_", "__init__", "****", "~a~", "``", "[a]()", "[](example.com)", "[a](not an address)", "![a](example.com)", "**a*",
  ])
  func shouldLeaveOtherSignsAlone(_ typed: String) {
    var editor = EditorState(sketch: "p x ")
    let id = editor.tree.roots[0]
    editor.select(.caret(id, 2))
    editor.type(typed, shortcuts: true)
    #expect(editor.tree[id]?.text == RichText("x " + typed))
  }

  @Test func shouldMakeALinkWithBalancedBrackets() {
    var editor = EditorState(sketch: "p")
    let id = editor.tree.roots[0]
    editor.focusEnd()
    editor.type("[Foo](example.com/a_(b))", shortcuts: true)
    #expect(editor.tree[id]?.text == RichText("Foo", InlineStyle(target: .url("https://example.com/a_(b)"))))
    #expect(editor.typingStyle == .plain)
  }

  @Test(arguments: [
    ("/", TypingTrigger.Kind.command, "", 0), ("hello /he", .command, "he", 6), ("/heading 1", .command, "heading 1", 0), ("(@Ann", .mention, "Ann", 1),
    ("see [[Plan of", .pageLink, "Plan of", 4), ("@a/b", .mention, "a/b", 0), ("@Ann /x", .command, "x", 5),
  ])
  func shouldFindATrigger(_ text: String, _ kind: TypingTrigger.Kind, _ query: String, _ start: Int) {
    #expect(TypingTrigger.before(text.utf16.count, in: RichText(text)) == TypingTrigger(kind: kind, query: query, range: start..<text.utf16.count))
  }

  @Test(arguments: ["", "and/or", "/ a", "/a  b", "me@example.com", "http://x", "/a\nb", "[a", "[[a]] b", "@" + String(repeating: "x", count: 100)])
  func shouldFindNoTrigger(_ text: String) {
    #expect(TypingTrigger.before(text.utf16.count, in: RichText(text)) == nil)
  }

  @Test func shouldFindNoTriggerInCodeALinkOrAnotherMention() {
    for style in [InlineStyle(marks: .code), InlineStyle(target: .url("https://example.com")), InlineStyle(target: .page(.new()))] {
      #expect(TypingTrigger.before(3, in: RichText(" /a", style)) == nil)
    }
    var editor = EditorState(sketch: "code x")
    editor.caret("x", 1)
    editor.type(" /")
    #expect(editor.trigger == nil)
  }

  @Test func shouldKeepADismissedMenuClosedUntilItIsTypedAnew() {
    var editor = EditorState(sketch: "p")
    editor.focusEnd()
    editor.type("/he")
    #expect(editor.trigger?.query == "he")
    editor.dismissTrigger()
    editor.type("a")
    #expect(editor.trigger == nil)
    let id = editor.tree.roots[0]
    editor.insertText("", replacing: 0..<4, in: .text(id), at: .distantPast)
    editor.type("/")
    #expect(editor.trigger?.query == "")
  }

  @Test func shouldCarryOutAMenuCommandAsOneStep() throws {
    var editor = EditorState(sketch: "p")
    editor.focusEnd()
    editor.type("/head")
    let id = editor.tree.roots[0]
    let heading = try #require(SlashCommand.all.first { $0.id == "heading_1" })
    let made = editor.stepsMade
    #expect(editor.apply(heading) == .done(.caret(id, 0)))
    #expect(editor.stepsMade == made + 1)
    #expect(editor.sketch == "h1")
    #expect(editor.undo() == .caret(id, 5))
    #expect(editor.sketch == "p /head" && editor.trigger == nil)
    editor.redo()
    editor.type("Title /table")
    let table = try #require(SlashCommand.all.first { $0.id == "table" })
    editor.apply(table)
    #expect(editor.tree.type(of: editor.tree.roots[1]) == .table && editor.tree[id]?.text == "Title ")
    guard case .text(let cell) = editor.selection, case .cell = cell.place else {
      Issue.record("The first cell has no caret")
      return
    }
    editor.undo()
    #expect(editor.sketch == "h1 Title /table")
  }

  @Test func shouldAskTheAppForWhatOnlyItHas() throws {
    var editor = EditorState(sketch: "p")
    editor.focusEnd()
    editor.type("/image")
    #expect(editor.apply(try #require(SlashCommand.matching("image").first)) == .asks(.image))
    #expect(editor.sketch == "p")
    editor.insertBlock(BlockBranch(Block(.image)))
    #expect(editor.sketch == "image\np")
  }

  @Test func shouldFindCommands() {
    #expect(SlashCommand.matching("").count == SlashCommand.all.count)
    #expect(Set(SlashCommand.all.map(\.id)).count == SlashCommand.all.count)
    #expect(SlashCommand.matching("H1").first?.id == "heading_1")
    #expect(SlashCommand.matching("to").map(\.id).prefix(3).contains("todo"))
    #expect(SlashCommand.matching("zzz").isEmpty)
    #expect(SlashCommand.matching("uber") { $0.id == "heading_1" ? "\u{DC}berschrift" : nil }.first?.id == "heading_1")
    let types = Set(
      SlashCommand.all.compactMap { command -> BlockType? in if case .insert(let type, _) = command.action { type } else { nil } })
    #expect(BlockType.allCases.filter(\.hasText).allSatisfy(types.contains))
  }

  @Test func shouldFormatWholeBlocksAndToggleBack() {
    var editor = EditorState(sketch: "p one\ndivider\np two\ncode x")
    editor.select(.blocks(editor.tree.roots))
    editor.toggle(.bold)
    #expect(editor.activeMarks == .bold)
    #expect(editor.tree[editor.id("two")]?.text == RichText("two", InlineStyle(marks: .bold)))
    #expect(editor.tree[editor.id("x")]?.text == "x")
    editor.toggle(.bold)
    #expect(editor.tree[editor.id("one")]?.text == "one")
    editor.setTextColor(.red)
    editor.setHighlight(.yellow)
    #expect(editor.tree[editor.id("one")]?.text == RichText("one", InlineStyle(color: .red, highlight: .yellow)))
    editor.clearFormatting()
    #expect(editor.tree[editor.id("one")]?.text == "one")
  }

  @Test func shouldClearFormattingAsOneStepAndOnlyWhereThereIsSome() {
    var editor = EditorState(sketch: "h1 one\np two\ncode x")
    let (one, two) = (editor.id("one"), editor.id("two"))
    editor.select(.blocks(editor.tree.roots))
    #expect(!editor.canClearFormatting)
    editor.select(.text(TextSelection(.text(two), 0..<2)))
    editor.setLink("example.com")
    #expect(!editor.canClearFormatting, "a link is no formatting")
    editor.toggle([.bold, .code])
    editor.setHighlight(.green)
    #expect(editor.canClearFormatting)
    editor.select(.text(TextSelection(.text(two), 2..<3)))
    #expect(!editor.canClearFormatting)
    editor.select(.blocks([one, two]))
    editor.toggle(.italic)
    #expect(editor.canClearFormatting)
    let made = editor.stepsMade
    editor.clearFormatting()
    #expect(editor.stepsMade == made + 1 && !editor.canClearFormatting)
    #expect(editor.tree[two]?.text == RichText("tw", InlineStyle(target: .url("https://example.com"))) + "o")
    #expect(editor.tree[one]?.text == "one" && editor.tree.type(of: one) == .heading1, "the block stays what it is")
    editor.undo()
    #expect(editor.tree[one]?.text == RichText("one", InlineStyle(marks: .italic)) && editor.canClearFormatting)
  }

  @Test func shouldClearTheStyleOfWhatIsTypedNext() {
    var editor = EditorState(sketch: "p\ncode x")
    editor.select(.caret(editor.tree.roots[0], 0))
    #expect(!editor.canClearFormatting)
    editor.toggle(.bold)
    #expect(editor.canClearFormatting)
    editor.clearFormatting()
    #expect(!editor.canClearFormatting && !editor.canUndo, "nothing on the page changed")
    editor.type("a")
    #expect(editor.tree[editor.tree.roots[0]]?.text == "a")
    editor.caret("x", 1)
    #expect(!editor.canClearFormatting && editor.clearFormatting() == nil)
  }

  @Test func shouldClearTheFormattingOfACaptionAndACell() throws {
    var editor = EditorState(sketch: "image\ntable a\n  row a=one")
    let (image, table) = (editor.tree.roots[0], editor.tree.roots[1])
    let row = try #require(editor.tree.children(of: table).first)
    for place in [TextPlace.caption(image), .cell(row, column: "a")] {
      if case .caption = place { editor.setText("one", of: place, selection: 3..<3, at: .distantPast) }
      editor.select(.text(TextSelection(place, 0..<3)))
      editor.toggle(.bold)
      #expect(editor.canClearFormatting && editor.tree.text(at: place) == RichText("one", InlineStyle(marks: .bold)))
      editor.clearFormatting()
      #expect(!editor.canClearFormatting && editor.tree.text(at: place) == "one")
    }
  }

  @Test func shouldSetChangeAndRemoveALink() {
    var editor = EditorState(sketch: "p see this now")
    let id = editor.tree.roots[0]
    editor.select(.text(TextSelection(.text(id), 4..<8)))
    #expect(editor.setLink("javascript:alert(1)") == nil)
    editor.setLink("example.com")
    editor.select(.caret(id, 6))
    #expect(editor.link?.url == "https://example.com" && editor.link?.range == 4..<8)
    editor.setLink("mail@example.com")
    #expect(editor.tree[id]?.text.targets == [.url("mailto:mail@example.com")])
    editor.select(.caret(id, 8))
    #expect(editor.typingStyle == .plain, "typing after a link is not part of it")
    editor.setLink(nil)
    #expect(editor.tree[id]?.text == "see this now")
    #expect(editor.setLink(nil) == nil)
  }

  @Test(arguments: [
    ("example.com", "https://example.com"), ("HTTPS://Example.com/A", "https://Example.com/A"), ("a@b.co", "mailto:a@b.co"), ("tel:123", "tel:123"),
    ("example.com:8080/x", "https://example.com:8080/x"),
    ("file:///etc", nil), ("JavaScript:x", nil), ("two words", nil), ("word", nil), ("", nil), ("1.5", nil), ("https:", nil),
  ])
  func shouldReadAnAddress(_ text: String, _ expected: String?) { #expect(LinkAddress.normalized(text) == expected) }

  @Test func shouldPutAMentionInPlaceOfItsTrigger() {
    var editor = EditorState(sketch: "p")
    editor.focusEnd()
    editor.type("ask @An")
    let page = PageID.new()
    editor.insertMention(.page(page), label: "Anna")
    let id = editor.tree.roots[0]
    #expect(editor.tree[id]?.text == RichText([InlineSpan("ask "), InlineSpan("Anna", InlineStyle(target: .page(page)))]))
    #expect(editor.selection == .caret(id, 8))
    editor.select(.text(TextSelection(.text(id), 0..<5)))
    editor.toggle(.bold)
    #expect(editor.tree[id]?.text.spans.count == 2, "a mention is formatted whole")
    editor.undo()
    editor.undo()
    #expect(editor.sketch == "p ask @An")
  }
}
