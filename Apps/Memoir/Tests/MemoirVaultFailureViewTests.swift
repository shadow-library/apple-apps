import ShadowAppShell
import Testing

@testable import Memoir

@Suite("MemoirVaultFailureView", TestTimeLimit.quick)
struct MemoirVaultFailureViewTests {
  @Test("should show the error code for a missing build version instead of the developer string")
  func shouldShowTheErrorCodeForAMissingBuildVersionInsteadOfTheDeveloperString() {
    let error = MemoirVaultOpenError.buildVersionUnavailable.vaultOpenError
    let view = MemoirVaultFailureView(error: error) {}
    #expect(view.detail == error.code)
    #expect(!view.detail.contains("CFBundleVersion"))
  }
}
