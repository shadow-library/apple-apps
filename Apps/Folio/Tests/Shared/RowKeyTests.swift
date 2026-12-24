import FolioCore
import Testing

@testable import Folio

@Suite("RowKey", TestTimeLimit.quick)
struct RowKeyTests {
  @Test("should keep plain keys as they are")
  func shouldKeepPlainKeys() {
    #expect(RowKey.make("weekly-review") == "weekly-review")
  }

  @Test("should tell apart words that fold to the same key")
  func shouldTellFoldedWordsApart() {
    let keys = ["Weekly review", "weekly review", "Weekly–review", "週報", "報告", ""].map(RowKey.make(_:))
    #expect(Set(keys).count == keys.count)
    #expect(keys.allSatisfy { key in key.allSatisfy { $0.isASCII && ($0.isLowercase || $0.isNumber || $0 == "-") } })
  }
}
