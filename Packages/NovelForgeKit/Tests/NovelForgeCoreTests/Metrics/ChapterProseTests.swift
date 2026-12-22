import Testing

@testable import NovelForgeCore

@Suite("Chapter prose", TestTimeLimit.quick)
struct ChapterProseTests {
  @Test func shouldCountLettersAndMessagesButNotPanelsNotesTablesOrImages() {
    let chapter = """
      One two.

      ```letter To Mara
      Come home.
      ```

      ```chat
      Teo: Now?
      ```

      ```system Status
      Level up
      ```

      ```note
      Thanks for reading.
      ```

      | A | B |
      |---|---|
      | c | d |

      ![The gale over the quay](image:0a1b)

      Three.
      """
    #expect(ProseMetrics.countProseWords(chapter) == 7)
  }

  @Test func shouldKeepTheWordsAroundAnInlineImage() {
    #expect(ProseMetrics.countProseWords("See ![the map](image:1) here.") == 4)
  }

  @Test func shouldKeepAFootnoteThatOpensLikeALink() {
    let markdown = "Text[^1].\n\n[^1]: data: the harbor counts"
    #expect(ProseMarkdown.sanitize(markdown) == markdown)
  }
}
