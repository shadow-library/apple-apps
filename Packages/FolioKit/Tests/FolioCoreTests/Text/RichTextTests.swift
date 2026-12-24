import ShadowCore
import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("RichText", TestTimeLimit.quick)
struct RichTextTests {
  private static let page = PageID.new()

  @Test func shouldJoinNeighboursOfOneStyleAndDropEmptySpans() {
    let text = RichText([InlineSpan("a"), InlineSpan(""), InlineSpan("b"), InlineSpan("c", InlineStyle(marks: .bold))])
    #expect(text.spans == [InlineSpan("ab"), InlineSpan("c", InlineStyle(marks: .bold))])
    #expect(text.plain == "abc")
  }

  @Test func shouldKeepEveryStyleThroughStorage() throws {
    let date = try #require(DateValue("2026-03-09T09:30/2026-03-10"))
    let text = RichText([
      InlineSpan("plain "), InlineSpan("all", InlineStyle(marks: [.bold, .italic, .underline, .strikethrough, .code], color: .red, highlight: .yellow)),
      InlineSpan("site", InlineStyle(target: .url("https://example.com"))), InlineSpan("Page", InlineStyle(target: .page(Self.page))),
      InlineSpan("Block", InlineStyle(target: .block(Self.page, .new()))), InlineSpan("Monday", InlineStyle(target: .date(date))),
    ])
    #expect(RichText(stored: text.stored) == text)
    #expect(try CanonicalJSON.decode(CanonicalJSON.encode(text.stored)) == text.stored)
  }

  @Test func shouldSplitAndJoinAtEveryOffset() {
    let text = RichText([InlineSpan("Héllo 👨‍👩‍👧 "), InlineSpan("wörld", InlineStyle(marks: .italic))])
    for offset in 0...text.length {
      let (head, tail) = text.split(at: offset)
      #expect(head + tail == text, "split at \(offset)")
    }
  }

  @Test func shouldToggleAMarkOverPartOfAText() {
    let text = RichText("abcdef")
    let bold = text.toggling(.bold, in: 1..<3)
    #expect(bold.spans.map(\.text) == ["a", "bc", "def"])
    #expect(bold.toggling(.bold, in: 0..<4).spans.map(\.text) == ["abcd", "ef"])
    #expect(bold.toggling(.bold, in: 1..<3) == text)
  }

  @Test func shouldKeepTwoMentionsOfOnePageApart() {
    let mention = InlineSpan("Page", InlineStyle(target: .page(Self.page)))
    #expect(RichText([mention, mention]).spans.count == 2)
  }

  @Test func shouldSplitIntoLinesKeepingStyles() {
    let text = RichText([InlineSpan("a\r\nb"), InlineSpan("c\n", InlineStyle(marks: .bold))])
    #expect(text.lines().map(\.plain) == ["a", "bc", ""])
  }
}

@Suite("CivilDate", TestTimeLimit.quick)
struct CivilDateTests {
  @Test func shouldRoundTripEveryDayOfFourCenturies() throws {
    var day = try #require(CivilDate("1899-12-31"))
    var last = day
    for _ in 0..<146_100 {
      day = day.adding(days: 1)
      #expect(last < day)
      let copy = CivilDate(year: day.year, month: day.month, day: day.day)
      if copy != day || CivilDate(day.description) != day { Issue.record("\(day)") }
      last = day
    }
  }

  @Test func shouldKnowWeekdaysAndMonthEnds() throws {
    let monday = try #require(CivilDate("2026-03-09"))
    #expect(monday.isoWeekday == 1)
    #expect(monday.startOfWeek(firstWeekday: 7).description == "2026-03-08")
    #expect(try #require(CivilDate("2026-01-31")).adding(months: 1).description == "2026-02-28")
    #expect(try #require(CivilDate("2026-01-31")).adding(months: -2).description == "2025-11-30")
    #expect(CivilDate("2026-02-29") == nil)
    #expect(CivilDate("2024-02-29") != nil)
  }

  @Test(arguments: ["2026-03-09", "2026-03-09T00:05", "2026-03-09/2026-03-11", "2026-03-09T10:00/2026-03-09T11:30"])
  func shouldReadBackADateItWrote(_ text: String) throws { #expect(try #require(DateValue(text)).text == text) }

  @Test(arguments: ["", "2026-3-9", "2026-03-09T24:00", "2026-03-09/", "2026-03-09T9:00"])
  func shouldRefuseWhatIsNoDate(_ text: String) { #expect(DateValue(text) == nil) }
}
