import Foundation
import ShadowReading
import ShadowTestSupport
import Testing

@testable import NovelForge

@Suite("ChapterFormat", TestTimeLimit.standard)
struct ChapterFormatTests {
  /// `‹` and `›` mark the selection, and `¦` alone the caret.
  private func applied(_ format: ChapterFormat, _ marked: String) -> String {
    let caret = marked.firstIndex(of: "¦")
    let start = marked.firstIndex(of: "‹")
    let lower = marked.distance(from: marked.startIndex, to: start ?? caret ?? marked.endIndex)
    let upper = marked.firstIndex(of: "›").map { marked.distance(from: marked.startIndex, to: $0) - 1 } ?? lower
    let text = marked.filter { !"¦‹›".contains($0) }
    let range = text.index(text.startIndex, offsetBy: lower)..<text.index(text.startIndex, offsetBy: upper)
    return shown(format.applied(to: text, over: range))
  }

  private func shown(_ formatted: FormattedText) -> String {
    var text = formatted.text
    guard !formatted.selection.isEmpty else {
      text.insert("¦", at: formatted.selection.lowerBound)
      return text
    }
    text.insert("›", at: formatted.selection.upperBound)
    text.insert("‹", at: formatted.selection.lowerBound)
    return text
  }

  @Test(
    "should mark and unmark the selected words",
    arguments: [
      (ChapterFormat.italic, "the ‹lamp› dimmed", "the *‹lamp›* dimmed"), (.italic, "the *‹lamp›* dimmed", "the ‹lamp› dimmed"),
      (.bold, "the *‹lamp›* dimmed", "the ***‹lamp›*** dimmed"), (.italic, "the **‹lamp›** dimmed", "the ***‹lamp›*** dimmed"),
      (.bold, "the ***‹lamp›*** dimmed", "the *‹lamp›* dimmed"), (.strikethrough, "‹eleven › names", "~~‹eleven›~~  names"),
      (.bold, "One ¦", "One **¦**"), (.italic, "‹One.\n\nTwo.›", "‹*One.*\n\n*Two.*›"),
    ])
  func inline(format: ChapterFormat, before: String, after: String) {
    #expect(applied(format, before) == after)
  }

  @Test(
    "should put a block in a paragraph of its own",
    arguments: [
      (ChapterFormat.sceneBreak, "One¦.\n\nTwo.", "One.\n\n***\n\n¦Two."), (.sceneBreak, "¦", "***\n\n¦"), (.quote, "One.\n¦\nTwo.", "One.\n\n> ¦\n\nTwo."),
      (.list, "‹one\ntwo›", "‹- one\n- two›\n\n"),
    ])
  func block(format: ChapterFormat, before: String, after: String) {
    #expect(applied(format, before) == after)
  }

  @Test("should fence the selected lines and offer the title to type over")
  func fences() {
    #expect(applied(.systemPanel, "One.\n\n‹Level up›\n\nTwo.") == "One.\n\n```system ‹Status›\nLevel up\n```\n\nTwo.")
    #expect(applied(.systemPanel, "One.¦") == "One.\n\n```system Status\n¦\n```\n\n")
    #expect(applied(.messages, "¦") == "```chat Messages\n‹Name: Message›\n```\n\n")
  }

  @Test(
    "should put a panel after the one the caret is in, and open a panel around others with more backticks",
    arguments: [
      ("```system Status\nLevel up¦\n```\n\nTwo.", "```system Status\nLevel up\n```\n\n```letter Letter\n¦\n```\n\nTwo."),
      ("```system Status\n‹Level up›\n```", "```system Status\nLevel up\n```\n\n```letter Letter\n¦\n```\n\n"),
      ("```system Status\nLevel up\n```\n\nTwo.¦", "```system Status\nLevel up\n```\n\nTwo.\n\n```letter Letter\n¦\n```\n\n"),
      ("‹One.\n\n```system Status\nLevel› up\n```", "````letter ‹Letter›\nOne.\n\n```system Status\nLevel up\n```\n````\n\n"),
      ("‹```system Status\nLevel up\n```›", "````letter ‹Letter›\n```system Status\nLevel up\n```\n````\n\n"),
    ])
  func fencesNearFences(before: String, after: String) {
    #expect(applied(.letter, before) == after)
  }

  @Test("should write blocks a reading app reads back")
  func readsBack() throws {
    for (format, kind) in [(ChapterFormat.systemPanel, PanelBlock.Kind.system), (.letter, .letter), (.messages, .chat), (.authorsNote, .note)] {
      let text = format.applied(to: "Words", over: "Words".startIndex..<"Words".startIndex).text
      #expect(try MarkdownParser().parse(text).contains { if case .panel(let panel) = $0 { panel.kind == kind } else { false } })
    }
    let table = ChapterFormat.table.applied(to: "", over: "".startIndex..<"".endIndex).text
    #expect(try MarkdownParser().parse(table).contains { if case .table = $0 { true } else { false } })
  }

  @Test("should put a table inside the panel the caret is in")
  func tableInPanel() throws {
    let text = applied(.table, "```system Status\nLevel up\n¦\n```").filter { !"‹›¦".contains($0) }
    let blocks = try MarkdownParser().parse(text)
    guard case .panel(let panel)? = blocks.first else {
      Issue.record("a panel was expected")
      return
    }
    #expect(blocks.count == 1)
    #expect(panel.blocks.contains { if case .table = $0 { true } else { false } })
  }

  @Test("should number a footnote after the ones the chapter has")
  func footnotes() {
    #expect(applied(.footnote, "One[^1] two¦.\n\n[^1]: First.") == "One[^1] two[^2].\n\n[^1]: First.\n\n[^2]: ¦")
  }

  @Test("should offer every format once")
  func offersEveryFormat() {
    #expect(Set(ChapterFormat.inline + ChapterFormat.blocks) == Set(ChapterFormat.allCases))
  }
}
