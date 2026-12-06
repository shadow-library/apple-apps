import ShadowAppShell
import Testing

@testable import Reader

@Suite("ReaderIdentity", TestTimeLimit.quick)
struct ReaderIdentityTests {
  @Test("should name the app under its reverse-DNS id with a library vault")
  func shouldNameTheAppUnderItsId() {
    #expect(AppIdentity.reader.id == "com.shadow.apps.reader")
    #expect(AppIdentity.reader.vaultNoun == "library")
    #expect(AppIdentity.reader.privacyPolicyURL == nil)
    #expect(AppIdentity.reader.supportURL == nil)
    #expect(AppIdentity.reader.contactAddress == nil)
  }
}
