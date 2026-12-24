import Foundation
import ShadowSync
import Testing

@Suite("StorageAccount", TestTimeLimit.quick)
struct StorageAccountTests {
  @Test("should show neither the id nor the label in any description")
  func shouldRedact() throws {
    let account = try #require(StorageAccount(id: "id-0042", label: "ada@example.com"))
    var dumped = ""
    dump([account], to: &dumped)

    for text in ["\(account)", String(reflecting: account), "\(Optional(account) as Any)", dumped] {
      #expect(!text.contains("0042") && !text.contains("ada"), "\(text)")
    }
  }

  @Test("should clean the label it is given and refuse an empty id")
  func shouldCleanTheLabel() throws {
    #expect(StorageAccount(id: "", label: "Ada") == nil)
    #expect(StorageAccount(id: "1", label: " Ada\u{0}\n Example\u{202E} ")?.label == "Ada Example")
    #expect(StorageAccount(id: "1", label: "\n \t")?.label == nil)
    #expect(StorageAccount(id: "1", label: String(repeating: "a", count: 400))?.label?.count == StorageAccount.maximumLabelLength)
  }
}
