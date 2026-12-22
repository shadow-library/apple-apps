import Foundation
import ShadowReading
import Testing

@Suite("Reading words", TestTimeLimit.quick)
struct ReadingWordsTests {
  @Test(arguments: [
    ("One two three.", 3), ("- one\n  - two\n- three", 3), ("| A | B |\n|---|:-:|\n| c d | e |", 5), ("```letter To Mara\nCome home.\n```", 4), ("```\nplain code\n```", 2),
    ("***", 0), ("![caption words](a.png)", 0), ("Wait — what?", 2), ("", 0),
  ])
  func shouldCountWordsAndNotMarkup(_ markdown: String, _ count: Int) {
    #expect(ReadingWords.count(in: markdown) == count)
  }
}
