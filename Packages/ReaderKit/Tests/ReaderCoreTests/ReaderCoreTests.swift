import Testing

@testable import ReaderCore

@Suite("ReaderCore", TestTimeLimit.quick)
struct ReaderCoreTests {
  @Test("should name its identifiers under the reader library domain")
  func shouldNameIdentifiersUnderTheLibraryDomain() {
    #expect(ReaderCore.identifier == "com.shadow.library.readercore")
    #expect(ReaderCore.catalogFormat.hasPrefix("com.shadow.apps.reader."))
    #expect(ReaderCore.kindPrefix == "rd_")
  }
}
