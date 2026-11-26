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
    UITestKeychainGuard.$arguments.withValue(arguments) {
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
    UITestKeychainGuard.$arguments.withValue(["/path/to/app", "-ShadowDemo"]) {
      let store = KeychainStore(service: "com.shadow.library.shadowkeychain.tests.uitest-guard.\(UUID().uuidString)", scope: .synced())
      #expect(!UITestKeychainGuard.isEnforced)
      do throws(SecureStoreError) {
        _ = try store.allKeys()
      } catch {
        #expect(error != .refusedInUITest)
      }
    }
  }

  @Test("should code the refusal")
  func shouldCodeTheRefusal() {
    #expect(SecureStoreError.refusedInUITest.code == "secure_store.refused_in_uitest")
  }
}
