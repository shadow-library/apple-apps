import Foundation
import ShadowAppShell
import ShadowTestSupport
import Testing

@testable import NovelForge

@Suite("VaultFailureView", TestTimeLimit.standard)
struct VaultFailureViewTests {
  @Test(
    "should show the error code and never the system description",
    arguments: [VaultOpenError.openFailed("disk I/O error at /private/var/vault.db"), .locationUnavailable("no container")]
  )
  func shouldShowTheErrorCodeAndNeverTheSystemDescription(error: VaultOpenError) {
    let view = VaultFailureView(error: error) {}
    #expect(view.detail == error.code)
    #expect(!view.detail.contains(error.localizedDescription))
  }
}
