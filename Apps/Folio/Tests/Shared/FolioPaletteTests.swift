import FolioCore
import Testing

@testable import Folio

@MainActor
@Suite("FolioPalette", TestTimeLimit.quick)
struct FolioPaletteTests {
  @Test("should give each color a token of its own")
  func shouldGiveDistinctTokens() {
    #expect(Set(FolioColor.allCases.map { FolioPalette.token($0) }).count == FolioColor.allCases.count)
  }
}
