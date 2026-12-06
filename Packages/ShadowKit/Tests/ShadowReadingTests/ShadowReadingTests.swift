import Testing

@testable import ShadowReading

@Suite("ShadowReading", TestTimeLimit.quick)
struct ShadowReadingTests {
  @Test("should keep the reading manifest at version 1")
  func shouldKeepTheManifestAtVersionOne() {
    #expect(ShadowReading.manifestFormat == "com.shadow.apps.novelforge.reading")
    #expect(ShadowReading.manifestVersion == 1)
  }
}
