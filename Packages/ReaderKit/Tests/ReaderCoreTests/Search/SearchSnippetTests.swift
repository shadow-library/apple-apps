import Foundation
import Testing

@testable import ReaderCore

@Suite("Search snippets", TestTimeLimit.quick)
struct SearchSnippetTests {
  private func slice(_ snippet: SearchSnippet, _ range: Range<Int>) -> String {
    let utf16 = snippet.text.utf16
    let start = utf16.index(utf16.startIndex, offsetBy: range.lowerBound)
    let end = utf16.index(utf16.startIndex, offsetBy: range.upperBound)
    return String(utf16[start..<end]) ?? ""
  }

  private func graphemeOffsets(_ text: String) -> Set<Int> {
    var offsets = Set<Int>()
    var position = 0
    for character in text {
      offsets.insert(position)
      position += character.utf16.count
    }
    offsets.insert(position)
    return offsets
  }

  @Test func shouldKeepAShortTextWholeWithItsMatchRanges() {
    let snippet = SnippetBuilder.make("The lamp and the other lamp.", terms: ["lamp"])
    #expect(snippet.text == "The lamp and the other lamp.")
    #expect(snippet.matches == [4..<8, 23..<27])
    #expect(!snippet.isTruncatedAtStart && !snippet.isTruncatedAtEnd)
  }

  @Test func shouldCountRangesInUTF16AroundEmoji() {
    let text = "👨‍👩‍👧‍👦 walked 👍🏽 to the lamp 🔦 and 🔦 again."
    let snippet = SnippetBuilder.make(text, terms: ["lamp"])
    #expect(slice(snippet, snippet.matches[0]) == "lamp")
    let offsets = graphemeOffsets(snippet.text)
    for range in snippet.matches { #expect(offsets.contains(range.lowerBound) && offsets.contains(range.upperBound)) }
  }

  @Test func shouldWidenAMatchToTheWholeGraphemeCluster() {
    let snippet = SnippetBuilder.make("A Cafe\u{301} au lait, a cafe\u{301}.", terms: ["cafe"])
    #expect(snippet.matches.count == 2)
    #expect(snippet.matches.map { slice(snippet, $0) } == ["Cafe\u{301}", "cafe\u{301}"])
    let split = SnippetBuilder.make("x\u{301}y", terms: ["x"])
    #expect(split.matches.map { slice(split, $0) } == ["x\u{301}"])
  }

  @Test func shouldWindowALongTextOnWordBoundariesWithoutSplittingClusters() {
    let filler = (0..<40).map { "word\($0)" }.joined(separator: " ")
    let text = filler + " 👨‍👩‍👧‍👦 the lamp burned 👍🏽 " + filler
    let snippet = SnippetBuilder.make(text, terms: ["lamp"])
    #expect(snippet.text.count <= SnippetBuilder.windowLength)
    #expect(snippet.isTruncatedAtStart && snippet.isTruncatedAtEnd)
    #expect(slice(snippet, snippet.matches[0]) == "lamp")
    #expect(!snippet.text.hasPrefix(" ") && !snippet.text.hasSuffix(" "))
    #expect(snippet.text.first?.isLetter == true && snippet.text.last?.isWhitespace == false)
    let offsets = graphemeOffsets(snippet.text)
    for range in snippet.matches { #expect(offsets.contains(range.lowerBound) && offsets.contains(range.upperBound)) }
  }

  @Test func shouldWindowAnUnbrokenCJKTextOnCharacterBoundaries() {
    let text = String(repeating: "雪国の夜は長い。", count: 30) + "北京" + String(repeating: "東京の朝。", count: 30)
    let snippet = SnippetBuilder.make(text, terms: ["北京"])
    #expect(snippet.text.count <= SnippetBuilder.windowLength)
    #expect(snippet.matches.map { slice(snippet, $0) } == ["北京"])
  }

  @Test func shouldMergeOverlappingMatchesOfSeveralTerms() {
    let snippet = SnippetBuilder.make("salt road", terms: ["salt", "alt r", "road"])
    #expect(snippet.matches == [0..<9])
  }

  @Test func shouldMatchWithoutRangesWhenNoTermIsFound() {
    let snippet = SnippetBuilder.make("Nothing to see.", terms: ["lamp"])
    #expect(snippet.matches.isEmpty)
    #expect(snippet.text == "Nothing to see.")
  }

  @Test func shouldWindowAMatchLongerThanTheWindowWithoutTrapping() {
    for length in [100, 256] {
      let term = String(repeating: "a", count: length)
      let text = String(repeating: "word ", count: 30) + term + String(repeating: " word", count: 30)
      let snippet = SnippetBuilder.make(text, terms: [term])
      #expect(snippet.text.count <= SnippetBuilder.windowLength)
      #expect(!snippet.matches.isEmpty)
      #expect(snippet.matches.allSatisfy { $0.upperBound <= snippet.text.utf16.count })
      let cjk = String(repeating: "雪", count: length)
      let unspaced = SnippetBuilder.make(String(repeating: "国", count: 50) + cjk + String(repeating: "国", count: 50), terms: [cjk])
      #expect(unspaced.text.count <= SnippetBuilder.windowLength)
      #expect(unspaced.matches.allSatisfy { $0.upperBound <= unspaced.text.utf16.count })
    }
  }

  @Test func shouldSnapMatchEdgesToGraphemeBoundariesNextToJoinedSequences() {
    let texts = ["🇯🇵🇺🇸lamp🇫🇷", "👍🏽lamp👍🏽", "👨‍👩‍👧‍👦lamp👨‍👩‍👧‍👦", "🇯🇵🇺🇸", "e\u{301}\u{301}x"]
    for text in texts {
      for term in ["lamp", "🇯", "\u{1F3FD}", "👩", "\u{200D}", "e", "x"] {
        let snippet = SnippetBuilder.make(text, terms: [term])
        let offsets = graphemeOffsets(snippet.text)
        for range in snippet.matches { #expect(offsets.contains(range.lowerBound) && offsets.contains(range.upperBound)) }
      }
    }
    let flags = SnippetBuilder.make("🇯🇵🇺🇸lamp🇫🇷", terms: ["lamp"])
    #expect(flags.matches.map { slice(flags, $0) } == ["lamp"])
  }
}
