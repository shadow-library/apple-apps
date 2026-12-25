import CoreGraphics
import FolioCore
import Foundation
import Testing

@testable import Folio

#if canImport(UIKit)
  import UIKit
#endif

@Suite("Text parts", TestTimeLimit.quick)
@MainActor
struct TextPartsTests {
  private let mixed: RichText =
    "Plain " + RichText("bold", InlineStyle(marks: .bold)) + RichText(" code", InlineStyle(marks: .code, color: .red)) + .day("2026-03-09") + .day("2026-03-09")
    + RichText(" \u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467} ", InlineStyle(highlight: .yellow)) + .link("site", "https://example.com")

  private func rendering(_ role: BlockTextStyle.Role = .body, isEditable: Bool = true) -> BlockTextRendering {
    var style = BlockTextStyle()
    style.role = role
    return BlockTextRendering(theme: BlockTextTheme(style: style), isEditable: isEditable) { MentionLook(title: "\($0.text)!", icon: .symbol("calendar", nil)) }
  }

  // Between text and view

  @Test(arguments: [BlockTextStyle.Role.body, .heading(1), .quote, .code, .caption, .headerCell])
  func shouldReadBackWhatItShows(_ role: BlockTextStyle.Role) {
    let shown = rendering(role).attributed(mixed)
    #expect(BlockTextRendering.text(in: shown) == mixed)
    #expect(!BlockTextRendering.hasForeignParts(shown))
    #expect(shown.length == TextUnits(mixed).shownLength)
  }

  #if canImport(UIKit)
    @Test func shouldTellTheLevelOfAHeadingWithItsWords() {
      func level(_ role: BlockTextStyle.Role) -> Int? {
        rendering(role).attributed("Packing").attribute(.accessibilityTextHeadingLevel, at: 0, effectiveRange: nil) as? Int
      }
      #expect(level(.heading(2)) == 2)
      #expect(level(.body) == nil)
    }
  #endif

  @Test func shouldTakeWordsOfTheSystemAsTyped() {
    let shown = NSMutableAttributedString(attributedString: rendering().attributed("One "))
    shown.append(NSAttributedString(string: "two"))
    #expect(BlockTextRendering.hasForeignParts(shown))
    #expect(BlockTextRendering.text(in: shown, typed: InlineStyle(marks: .bold)) == "One " + RichText("two", InlineStyle(marks: .bold)))
  }

  @Test func shouldMarkWhatWasFoundAndReadTheSameText() {
    var style = BlockTextStyle()
    style.matches = BlockTextMatches(ranges: [3..<8, 14..<18, 90..<99], current: 14..<18)
    let marked = BlockTextRendering(theme: BlockTextTheme(style: style)) { MentionLook(title: $0.text) }
    #expect(BlockTextRendering.text(in: marked.attributed(mixed)) == mixed)
    let pieces = style.matches.pieces(of: mixed)
    #expect(pieces.compactMap { $0.mark == nil ? nil : $0.span.text } == ["in ", "bo", "e", "2026-03-09"])
    #expect(pieces.map(\.mark).filter { $0 == .current }.count == 2)
    #expect(pieces.map(\.span.text).joined() == mixed.plain)
    #expect(BlockTextMatches().pieces(of: mixed).count == mixed.spans.count)
  }

  @Test func shouldFindMentions() {
    let shown = rendering().attributed(mixed)
    #expect(MentionAttachment.ranges(in: shown, NSRange(location: 0, length: shown.length)).map(\.location) == [15, 16])
  }

  @Test func shouldCountBothWays() {
    let units = TextUnits("On " + .day("2026-03-09") + " go")
    #expect((0...3).map(units.shown) == [0, 1, 2, 3])
    #expect([4, 12, 13, 16].map { units.shown($0) } == [3, 4, 4, 7])
    #expect((0...7).map(units.offset) == [0, 1, 2, 3, 13, 14, 15, 16])
    #expect(units.range(3..<4) == 3..<13)
    #expect(units.shown(3..<13) == 3..<4)
  }

  // Changes

  @Test func shouldFindTheStretchThatDiffers() {
    func stretch(_ old: String, _ new: String) -> [Range<Int>] {
      let found = TextStretch(from: old, to: new)
      return [found.old, found.new]
    }
    #expect(stretch("Hello", "Hello") == [5..<5, 5..<5])
    #expect(stretch("Hello", "Help") == [3..<5, 3..<4])
    #expect(stretch("aa", "aaa") == [2..<2, 2..<3])
    #expect(stretch("", "abc") == [0..<0, 0..<3])
    // Both start with the same half of a pair.
    #expect(stretch("a\u{1F600}b", "a\u{1F601}b") == [1..<3, 1..<3])
  }

  @Test func shouldBecomeAnotherTextInPlace() {
    let texts: [RichText] = [
      .empty, mixed, "Plain", RichText("Plain", InlineStyle(marks: .italic)), .day("2026-03-09"), .day("2026-03-10"), mixed + "!", "Plain " + mixed, RichText(mixed.plain),
    ]
    let held = NSMutableAttributedString(string: "")
    for from in texts {
      for to in texts {
        held.become(rendering().attributed(from))
        held.become(rendering().attributed(to))
        #expect(BlockTextRendering.text(in: held) == to)
        #expect(held.isEqual(to: rendering().attributed(to)) || to.spans.contains(where: \.style.isMention))
      }
    }
  }

  // Links and mentions

  @Test func shouldFindTheItemAtACaret() {
    let text = "a " + RichText.link("si", "https://x.org") + RichText("te", InlineStyle(marks: .bold, target: .url("https://x.org"))) + " " + .day("2026-03-09")
    #expect(InlineItem.at(3..<3, in: text)?.range == 2..<6)
    #expect(InlineItem.at(3..<3, in: text)?.words == "site")
    #expect(InlineItem.at(0..<0, in: text) == nil)
    #expect(InlineItem.at(7..<7, in: text)?.range == 7..<17)
    #expect(InlineItem.at(17..<17, in: text)?.range == 7..<17)
    #expect(InlineItem.at(7..<17, in: text)?.range == 7..<17)
    #expect(InlineItem.at(1..<17, in: text) == nil)
    #expect(InlineItem.all(in: text).count == 2)
    #expect(InlineItem.covering(5, in: text)?.range == 2..<6)
    #expect(InlineItem.covering(6, in: text) == nil)
  }

  @Test func shouldKeepNeighboringMentionsApart() { #expect(InlineItem.all(in: .day("2026-03-09") + .day("2026-03-09")).map(\.range) == [0..<10, 10..<20]) }

  @Test(arguments: ["https://example.com/a", "http://example.com", "mailto:a@example.com", "example.com", "a@example.com"])
  func shouldOpenTheWebAndMail(_ address: String) { #expect(LinkOpening.url(address) != nil) }

  @Test(arguments: ["javascript:alert(1)", "file:///etc/passwd", "shortcuts://run", "tel:123", "https:", "https://", "", "two words"])
  func shouldOpenNothingElse(_ address: String) { #expect(LinkOpening.url(address) == nil) }

  // Selected words

  @Test func shouldShowOnlyWhatAllSelectedWordsShare() {
    let text = RichText("ab", InlineStyle(marks: [.bold, .italic], color: .red)) + RichText("cd", InlineStyle(marks: .bold, color: .blue))
    let both = SelectionStyle(text, 0..<4, typing: .plain)
    #expect(both.marks == .bold)
    #expect(both.color == nil)
    #expect(SelectionStyle(text, 0..<2, typing: .plain).color == .red)
    #expect(SelectionStyle(text, 1..<1, typing: InlineStyle(marks: .code)).marks == .code)
  }

  @Test func shouldChangeOnePartOfAStyle() {
    let style = InlineStyle(marks: .bold, color: .red)
    #expect(style.changed(.toggle(.bold)) == InlineStyle(color: .red))
    #expect(style.changed(.toggle(.italic)).marks == [.bold, .italic])
    #expect(style.changed(.color(nil)) == InlineStyle(marks: .bold))
    #expect(style.changed(.highlight(.blue)).highlight == .blue)
    let link = InlineTarget.url("https://example.com")
    #expect(InlineStyle(marks: [.bold, .code], color: .red, highlight: .blue, target: link).changed(.clear) == InlineStyle(target: link))
  }

  @Test func shouldKnowWhereThereIsFormattingToClear() {
    let text = "a " + RichText("bold", InlineStyle(marks: .bold)) + " " + RichText("red", InlineStyle(color: .red)) + .link("site", "https://example.com")
    func isFormatted(_ range: Range<Int>, typing: InlineStyle = .plain) -> Bool { SelectionStyle(text, range, typing: typing).isFormatted }
    #expect(!isFormatted(0..<2) && isFormatted(0..<3) && isFormatted(7..<10) && !isFormatted(10..<14), "a link is no formatting")
    #expect(!isFormatted(4..<4) && isFormatted(0..<0, typing: InlineStyle(highlight: .green)))
  }

  // Code

  @Test func shouldIndentLinesOfCode() throws {
    let one = try #require(CodeIndent.edit("ab", 1..<1, isBackward: false))
    #expect(one.range == 1..<1)
    #expect(one.words == "  ")
    #expect(one.selection == 3..<3)
    let two = try #require(CodeIndent.edit("a\n\nb\nc", 0..<5, isBackward: false))
    #expect(two.range == 0..<4)
    #expect(two.words == "  a\n\n  b")
    let back = try #require(CodeIndent.edit("  a\n\tb", 3..<6, isBackward: true))
    #expect(back.words == "a\nb")
    #expect(back.selection == 1..<3)
    #expect(CodeIndent.edit("a", 1..<1, isBackward: true) == nil)
  }

  @Test func shouldReadTheDirectionFromTheFirstLetter() {
    #expect(TextDirection.isRightToLeft("12 \u{5E9}a") == true)
    #expect(TextDirection.isRightToLeft("a\u{5E9}") == false)
    #expect(TextDirection.isRightToLeft("12 !") == nil)
  }

  // Beside the words

  @Test func shouldFindASideWithRoom() {
    let area = CGRect(x: 0, y: 0, width: 320, height: 500)
    let low = CGRect(x: 200, y: 400, width: 1, height: 20)
    #expect(PopupPlacement.side(for: 60, beside: low, in: area, preferring: .below) == .below)
    #expect(PopupPlacement.side(for: 300, beside: low, in: area, preferring: .below) == .above)
    let menu = PopupPlacement(CGSize(width: 296, height: 300), on: .above, of: low, in: area)
    #expect(menu.frame == CGRect(x: 24, y: 94, width: 296, height: 300))
    let mirrored = PopupPlacement(CGSize(width: 100, height: 50), on: .below, of: low, in: area, isRightToLeft: true)
    #expect(mirrored.frame.maxX == 201)
  }

  @Test func shouldNeverLeaveTheRoomThereIs() {
    let area = CGRect(x: 0, y: 0, width: 200, height: 200)
    let words = CGRect(x: 180, y: 90, width: 40, height: 20)
    let bar = PopupPlacement(CGSize(width: 400, height: 400), on: .below, of: words, in: area)
    #expect(area.contains(bar.frame))
    #expect(PopupPlacement.isShown(words, in: area))
    #expect(!PopupPlacement.isShown(words.offsetBy(dx: 0, dy: 300), in: area))
  }

  private let window = CGRect(x: 0, y: 0, width: 390, height: 844)

  @Test("should have the whole window before the keyboard has a frame")
  func shouldIgnoreAKeyboardWithoutAFrame() {
    #expect(PopupPlacement.top(ofKeyboard: .zero, with: nil, in: window) == 844)
  }

  @Test("should end where a keyboard that is put away stands")
  func shouldKnowAKeyboardThatIsPutAway() {
    #expect(PopupPlacement.top(ofKeyboard: CGRect(x: 0, y: 810, width: 390, height: 0), with: nil, in: window) == 810)
  }

  @Test("should end above the format bar where the keyboard's frame leaves it out")
  func shouldEndAboveTheFormatBar() {
    let (keyboard, bar) = (CGRect(x: 0, y: 550, width: 390, height: 294), CGRect(x: 0, y: 482, width: 390, height: 68))
    #expect(PopupPlacement.top(ofKeyboard: keyboard, with: bar, in: window) == 482)
  }

  @Test("should end above the format bar before the keyboard has a frame")
  func shouldEndAboveTheFormatBarWithoutAFrame() {
    #expect(PopupPlacement.top(ofKeyboard: .zero, with: CGRect(x: 0, y: 482, width: 390, height: 68), in: window) == 482)
  }

  @Test("should have the whole window beside a keyboard that floats with its format bar")
  func shouldIgnoreABarThatFloats() {
    let (keyboard, bar) = (CGRect(x: 0, y: 824, width: 390, height: 20), CGRect(x: 0, y: 380, width: 390, height: 68))
    #expect(PopupPlacement.top(ofKeyboard: keyboard, with: bar, in: window) == 824)
  }

  @Test("should have the whole window before the format bar has a place")
  func shouldIgnoreABarWithoutAPlace() {
    #expect(PopupPlacement.top(ofKeyboard: .zero, with: CGRect(x: 0, y: 0, width: 390, height: 68), in: window) == 844)
  }

  @Test("should end where the keyboard begins when its frame holds the format bar")
  func shouldEndAboveAKeyboardWithItsBar() {
    let (keyboard, bar) = (CGRect(x: 0, y: 480, width: 390, height: 364), CGRect(x: 0, y: 482, width: 390, height: 68))
    #expect(PopupPlacement.top(ofKeyboard: keyboard, with: bar, in: window) == 480)
  }
}
