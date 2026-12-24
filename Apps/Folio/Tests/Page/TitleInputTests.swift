import Testing

@testable import Folio

@Suite("Title input", TestTimeLimit.quick)
nonisolated struct TitleInputTests {
  @Test func shouldLeaveOnReturnAlone() {
    #expect(TitleInput("Plan\n", from: "Plan") == .leaves)
    #expect(TitleInput("Pl\nan", from: "Plan") == .leaves)
    #expect(TitleInput("\n", from: "") == .leaves)
  }

  @Test func shouldMakePastedLinesOne() {
    #expect(TitleInput("Plan\nfor May", from: "Plan") == .words("Plan for May"))
    #expect(TitleInput("One\r\n\nTwo\u{2028}Three", from: "") == .words("One Two Three"))
  }

  @Test func shouldKeepWordsAsTheyAre() {
    #expect(TitleInput(" Plan  B ", from: "Plan") == .words(" Plan  B "))
    #expect(TitleInput("", from: "P") == .words(""))
  }
}
