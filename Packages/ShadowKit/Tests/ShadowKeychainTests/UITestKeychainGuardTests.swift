import Foundation
import ShadowCore
import Testing

@testable import ShadowKeychain

@Suite("UITestKeychainGuard", TestTimeLimit.quick)
struct UITestKeychainGuardTests {
  private static let uiTestLaunches = [["-ShadowUITest"], ["-ShadowUITest", "-ShadowUITestVault", "bogus"], ["-ShadowUITestScenario", "fresh"], ["-ShadowUITestBogus"]]
  private static let scopes: [KeychainStore.Scope] = [.synced(.afterFirstUnlock), .device(.afterFirstUnlockThisDeviceOnly)]

  @Test("should refuse every keychain call in a UI-test process, whether or not its options parse", arguments: uiTestLaunches)
  func shouldRefuseEveryCall(arguments: [String]) {
    UITestKeychainGuard.$process.withValue(UITestProcess(arguments: arguments)) {
      for scope in Self.scopes {
        let store = KeychainStore(service: "com.shadow.library.shadowkeychain.tests.uitest-guard", scope: scope)
        #expect(throws: SecureStoreError.refusedInUITest) { try store.data(forKey: "item") }
        #expect(throws: SecureStoreError.refusedInUITest) { try store.setData(Data([1]), forKey: "item") }
        #expect(throws: SecureStoreError.refusedInUITest) { try store.insertData(Data([1]), forKey: "item") }
        #expect(throws: SecureStoreError.refusedInUITest) { try store.removeValue(forKey: "item") }
        #expect(throws: SecureStoreError.refusedInUITest) { try store.allKeys() }
      }
    }
  }

  @Test("should leave an ordinary process's keychain calls alone")
  func shouldAllowOrdinaryProcesses() {
    UITestKeychainGuard.$process.withValue(UITestProcess(arguments: ["/path/to/app", "-ShadowDemo"])) {
      let store = KeychainStore(service: "com.shadow.library.shadowkeychain.tests.uitest-guard.\(UUID().uuidString)", scope: .synced())
      #expect(!UITestKeychainGuard.isEnforced)
      do throws(SecureStoreError) {
        _ = try store.allKeys()
      } catch {
        #expect(error != .refusedInUITest)
      }
    }
  }

  @Test("should refuse keychain calls in the .uitest bundle without UI-test arguments, unless it hosts tests")
  func shouldGuardTheUITestBundle() {
    let launchedByHand = UITestProcess(arguments: ["/path/to/app"], bundleIdentifier: "com.shadow.apps.guardtest.uitest")
    UITestKeychainGuard.$process.withValue(launchedByHand) {
      let store = KeychainStore(service: "com.shadow.library.shadowkeychain.tests.uitest-guard", scope: .device())
      #expect(throws: SecureStoreError.refusedInUITest) { try store.data(forKey: "item") }
    }
    UITestKeychainGuard.$process.withValue(UITestProcess(arguments: [], bundleIdentifier: "com.shadow.apps.guardtest.uitest", isHostedByTests: true)) {
      #expect(!UITestKeychainGuard.isEnforced)
    }
    UITestKeychainGuard.$process.withValue(UITestProcess(arguments: [], bundleIdentifier: "com.shadow.apps.guardtest")) {
      #expect(!UITestKeychainGuard.isEnforced)
    }
  }

  @Test("should code the refusal")
  func shouldCodeTheRefusal() {
    #expect(SecureStoreError.refusedInUITest.code == "secure_store.refused_in_uitest")
  }
}
