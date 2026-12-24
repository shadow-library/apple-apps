import Foundation
import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("SearchQuery", TestTimeLimit.quick)
struct SearchQueryTests {
  @Test func shouldTakeWordsPhrasesAndWhatToLeaveOut() {
    let query = SearchQuery("  plan \"next  week\" -draft -\"old plan\" PLAN - \u{201C}curly one\u{201D} \"open end")
    #expect(query.terms == ["plan", "next week", "-", "curly one", "open end"])
    #expect(query.excluded == ["draft", "old plan"])
    #expect(query.filters == SearchFilters())
  }

  @Test func shouldReadFilters() {
    let query = SearchQuery("tag:work tag:\"to do\" -tag:old in:title type:row TYPE:data is:favourite words")
    #expect(query.terms == ["words"])
    #expect(query.filters.tags == ["work", "to do"] && query.filters.excludedTags == ["old"])
    #expect(query.filters.titlesOnly && query.filters.favoritesOnly && query.filters.types == [.row, .database])
    #expect(SearchQuery("-type:row").filters.types == [.page, .folder, .database])
    #expect(SearchQuery("in:trash").filters.trash == .only && SearchQuery("in:tem").filters.templates == .only)
  }

  @Test func shouldLookForWhatIsNoFilter() {
    #expect(SearchQuery("https://example.com in:2026 note:x type:\"big thing\"").terms == ["https://example.com", "in:2026", "note:x", "type:big thing"])
    #expect(SearchQuery("-in:title").excluded == ["in:title"])
    let typing = SearchQuery("tag: in:t type: is:")
    #expect(typing.isEmpty && typing.filters == SearchFilters(), "a filter still being typed asks for nothing yet")
  }

  @Test func shouldBeEmptyWhenNothingIsAskedFor() {
    for text in ["", "   ", "\"\"", "\n\t\u{0}", "\"", "-\"\""] { #expect(SearchQuery(text).isEmpty, "\(text.debugDescription)") }
    var filters = SearchFilters()
    filters.trash = .with
    #expect(SearchQuery("", filters: filters).isEmpty)
    filters.trash = .only
    #expect(!SearchQuery("", filters: filters).isEmpty)
    #expect(!SearchQuery("-x").isEmpty)
  }

  @Test func shouldBoundWhatItTakes() {
    let query = SearchQuery((0..<100).map { "w\($0)" }.joined(separator: " "))
    #expect(query.terms.count == SearchQuery.maximumTerms)
    #expect(SearchQuery(String(repeating: "x", count: 5000)).terms.first?.count == SearchQuery.maximumLength)
  }

  @Test func shouldTakeAnyTextApart() throws {
    let pieces = ["\"", "-", ":", " ", "tag:", "in:", "a", "\u{0}", "'", "*", "(", ")", "\u{301}", "e\u{301}", "\u{1F468}\u{200D}\u{1F469}", "\n", "\u{201D}", "type:page"]
    try forAll(iterations: 300) { generator in
      let text = (0..<Int(generator.next() % 20)).map { _ in pieces[Int(generator.next() % UInt64(pieces.count))] }.joined()
      let query = SearchQuery(text)
      #expect(!(query.terms + query.excluded).contains { $0.isEmpty || $0.contains("\u{0}") }, "\(text.debugDescription)")
    }
  }
}

@Suite("TextSnippet", TestTimeLimit.quick)
struct TextSnippetTests {
  private static func marked(_ snippet: TextSnippet) -> [String] {
    snippet.matches.map { range in
      let units = snippet.text.utf16
      let start = units.index(units.startIndex, offsetBy: range.lowerBound)
      return String(snippet.text[start..<units.index(start, offsetBy: range.count)])
    }
  }

  @Test func shouldCutAroundTheFirstMatchOnOneLine() {
    let text = String(repeating: "word ", count: 60) + "\nthe needle\tis here " + String(repeating: "more ", count: 60)
    let snippet = TextSnippet(text, terms: ["NEEDLE", "more"])
    #expect(snippet.isCutAtStart && snippet.isCutAtEnd && snippet.text.count <= TextSnippet.length)
    #expect(snippet.text.contains("the needle is here") && !snippet.text.contains("\n"))
    #expect(Self.marked(snippet).first == "needle" && Self.marked(snippet).contains("more"))
    #expect(snippet.text.hasPrefix("word ") && !snippet.text.hasSuffix("mor"))
  }

  @Test func shouldNeverCutACharacter() {
    let family = "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}"
    let text = String(repeating: family, count: 100) + "Cafe\u{301}s" + String(repeating: family, count: 200)
    let snippet = TextSnippet(text, terms: ["cafe"])
    #expect(Self.marked(snippet) == ["Cafe\u{301}"])
    #expect(snippet.text.count <= TextSnippet.length && snippet.text.allSatisfy { String($0) == family || $0.isLetter })
  }

  @Test func shouldShowTheBeginningWhenNothingMatches() {
    let snippet = TextSnippet("short\r\ntext", terms: ["nothing"])
    #expect(snippet.text == "short  text" && snippet.matches.isEmpty && !snippet.isCutAtStart && !snippet.isCutAtEnd)
    #expect(TextSnippet("", terms: ["x"]).text.isEmpty)
  }

  @Test func shouldJoinMatchesThatOverlap() { #expect(Self.marked(TextSnippet("banana split", terms: ["ana", "nan", "split"])) == ["anan", "split"]) }
}
