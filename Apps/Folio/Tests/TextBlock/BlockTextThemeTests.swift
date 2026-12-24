import FolioCore
import Foundation
import ShadowCore
import ShadowDesignSystem
import Testing

@testable import Folio

@Suite("Text looks", TestTimeLimit.quick)
@MainActor
struct BlockTextThemeTests {
  private func theme(_ role: BlockTextStyle.Role = .body, _ change: (inout BlockTextStyle) -> Void = { _ in }) -> BlockTextTheme {
    var style = BlockTextStyle()
    style.role = role
    change(&style)
    return BlockTextTheme(style: style)
  }

  @Test func shouldSetTitlesLargerThanWords() {
    #expect(theme(.heading(1)).size > theme(.heading(2)).size)
    #expect(theme(.heading(2)).size > theme(.heading(3)).size)
    #expect(theme(.heading(3)).size > theme().size)
    #expect(theme(.caption).size < theme().size)
    #expect(theme(.body) { $0.isSmall = true }.size < theme().size)
  }

  @Test func shouldLetAnOwnColorWinAndAFinishedLineBeQuiet() {
    let blue = theme(.body) { $0.color = .blue }
    #expect(blue.inkToken(for: .plain) == FolioPalette.token(.blue))
    #expect(blue.inkToken(for: InlineStyle(color: .red)) == FolioPalette.token(.red))
    let done = theme(.body) { $0.isDone = true }
    #expect(done.inkToken(for: InlineStyle(color: .red)) == .textSecondary)
    #expect(done.isStruck(.plain))
  }

  @Test func shouldPutInlineCodeOnAWellButNotCode() {
    #expect(theme().groundToken(for: InlineStyle(marks: .code)) != nil)
    #expect(theme(.code).groundToken(for: InlineStyle(marks: .code)) == nil)
    #expect(theme().groundToken(for: InlineStyle(highlight: .yellow))?.token == FolioPalette.token(.yellow))
  }

  @Test func shouldShowTheTitleAPageHasNow() {
    let page = PageID(UUID.v7())
    let mention = InlineSpan("Old title", InlineStyle(target: .page(page)))
    let text = RichText([InlineSpan("See "), mention])
    let looks = [mention: MentionLook(title: "New title", icon: .emoji("\u{1F4D3}"))]
    #expect(String(LabelRendering(theme: theme(), looks: looks).attributed(text).characters) == "See \u{1F4D3}\u{A0}New title")
    #expect(String(LabelRendering(theme: theme(), looks: [:]).attributed(text).characters) == "See Old title")
  }

  @Test func shouldKeepTheWordsOfAMentionUntilItsPageIsRead() {
    let mention = InlineSpan("Plan", InlineStyle(target: .page(PageID(UUID.v7()))))
    #expect(MentionDirectory.look(for: mention, reference: nil, today: nil) { _ in nil }.title == "Plan")
    #expect(MentionDirectory.look(for: mention, reference: nil, today: nil) { _ in nil }.standing == .live)
  }

  @Test func shouldKeepEveryIDDistinct() {
    #expect(Set(TextBlockAccessibilityID.fixed).count == TextBlockAccessibilityID.fixed.count)
    #expect(TextBlockAccessibilityID.menuRow("turn_heading_1") == "folio.text.menu.item.row.turn-heading-1")
  }
}
