import ShadowAppShell
import Testing

@testable import Accrue

@Suite("AccrueVaultFailureView", TestTimeLimit.quick)
struct AccrueVaultFailureViewTests {
  @Test("should show the error code for a failed open instead of the developer string")
  func shouldShowTheErrorCodeForAFailedOpenInsteadOfTheDeveloperString() {
    let error = AccrueVaultOpenError.openFailed("unable to open database file").vaultOpenError
    let view = AccrueVaultFailureView(error: error) {}
    #expect(view.detail == error.code)
    #expect(!view.detail.contains("database file"))
  }
}
