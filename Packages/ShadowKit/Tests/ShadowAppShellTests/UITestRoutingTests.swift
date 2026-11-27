import Foundation
import ShadowAI
import ShadowCore
import ShadowSync
import ShadowSyncRuntime
import Testing

@testable import ShadowAppShell
@testable import ShadowKeychain

/// Each place the shell decides between the owner's defaults or keychain and a UI test's, taken with the mode a `-ShadowUITest` launch would give.
@MainActor
@Suite("UI-test routing", TestTimeLimit.quick)
struct UITestRoutingTests {
  private let identity: AppIdentity
  private let suiteName: String
  private let ownSuiteName: String
  private let mode: UITestMode

  init() throws {
    let test = (Test.current?.name ?? "suite").lowercased().filter { $0.isLetter || $0.isNumber }
    identity = AppIdentity(
      id: "com.shadow.apps.uitestroutingtests.\(test)", displayName: "UI Test Routing", vaultNoun: "library", vaultTitle: "Library",
      exampleBucketName: "my-notes")
    suiteName = identity.id + ".uitest"
    ownSuiteName = identity.id + ".own"
    mode = try #require(try UITestMode(arguments: ["-ShadowUITest"], temporaryDirectory: FileManager.default.temporaryDirectory))
  }

  @Test("should route AppDefaults to the .uitest suite in UI-test mode and to the given or standard domain otherwise")
  func shouldRouteAppDefaults() throws {
    defer { clean() }
    let own = try #require(UserDefaults(suiteName: ownSuiteName))

    AppDefaults.resolve(nil, for: identity, in: mode).set(1, forKey: key("nil"))
    AppDefaults.resolve(.standard, for: identity, in: mode).set(1, forKey: key("standard"))
    AppDefaults.resolve(own, for: identity, in: nil).set(1, forKey: key("own"))

    #expect(persisted(suiteName).keys.sorted() == [key("nil"), key("standard")])
    #expect(persisted(ownSuiteName).keys.sorted() == [key("own")])
    #expect(AppDefaults.resolve(nil, for: identity, in: nil) === UserDefaults.standard)
    assertStandardUntouched()
  }

  @Test("should open a suite by name, giving the app's own domain under its bundle id to the app's defaults")
  func shouldRouteSuitesByName() {
    defer { clean() }
    let routed = { self.mode.defaults(for: self.identity) }

    AppDefaults.suite(named: "com.example.host", bundleIdentifier: "com.example.host", otherwise: routed).set(1, forKey: key("bundle"))
    AppDefaults.suite(named: nil, bundleIdentifier: "com.example.host", otherwise: routed).set(1, forKey: key("nil"))
    AppDefaults.suite(named: ownSuiteName, bundleIdentifier: "com.example.host", otherwise: routed).set(1, forKey: key("own"))

    #expect(persisted(suiteName).keys.sorted() == [key("bundle"), key("nil")])
    #expect(persisted(ownSuiteName).keys.sorted() == [key("own")])
    assertStandardUntouched()
  }

  @Test("should name the demo's suite under .uitest in UI-test mode")
  func shouldRouteDemoDefaults() {
    #expect(DemoDefaults.suiteName(for: identity, in: mode) == identity.id + ".uitest.demo")
    #expect(DemoDefaults.suiteName(for: identity, in: nil) == identity.id + ".demo")
  }

  @Test("should keep diagnostics archives in a .uitest folder in UI-test mode and in the app's own folder otherwise")
  func shouldRouteDiagnosticsArchives() {
    #expect(DiagnosticsArchives.folderName(for: identity, in: mode) == identity.id + ".uitest.diagnostics")
    #expect(DiagnosticsArchives.folderName(for: identity, in: nil) == identity.id + ".diagnostics")
    #expect(DiagnosticsArchives.live(identity: identity).directory.lastPathComponent == identity.id + ".diagnostics")
  }

  @Test("should keep sync's secure stores in memory in UI-test mode and in the keychain otherwise")
  func shouldRouteSyncSecureStores() throws {
    let uiTest = SyncWiring.secureStores(app: identity.id, sharedAccessGroup: nil, in: mode)
    let owner = SyncWiring.secureStores(app: identity.id, sharedAccessGroup: nil, in: nil)

    for store in [uiTest.ring, uiTest.credentials, uiTest.marker, uiTest.tokens] { try #require(!(store is KeychainStore)) }
    for store in [owner.ring, owner.credentials, owner.marker, owner.tokens] { #expect(store is KeychainStore) }
    try uiTest.ring.setString("ring key", forKey: "vault")

    #expect(try mode.secureStore(service: "\(identity.id).sync").string(forKey: "vault") == "ring key")
    #expect(Self.keychainItem(KeychainStore(service: "\(identity.id).sync", scope: .synced(.afterFirstUnlock)), key: "vault") == nil)
  }

  @Test("should give live AI the keychain and the given defaults outside UI-test mode")
  func shouldBuildOwnerAIOutsideUITestMode() throws {
    defer { clean() }
    let own = try #require(UserDefaults(suiteName: ownSuiteName))
    let services = AIServices.live(identity: identity, disclosures: [.fixtureText], requestGuard: { _ in nil }, offersUnrestrictedModel: false, defaults: own, in: nil)

    services.update { $0.provider = .openRouter }

    #expect(services.keys.store is KeychainStore)
    #expect(persisted(ownSuiteName)[identity.aiSettingsKey] != nil)
    #expect(persisted(suiteName).isEmpty)
  }

  @Test("should measure no vault folder for a UI test's diagnostics, and the owner's otherwise")
  func shouldRouteDiagnosticsVaults() {
    #expect(DiagnosticsBuilder.ownerVaults(in: mode, bundleIdentifier: identity.id) == nil)
    #expect(DiagnosticsBuilder.ownerVaults(in: nil, bundleIdentifier: identity.id)?.lastPathComponent == "Vaults")
  }

  @Test("should refuse CloudKit sync to a UI test and nothing else")
  func shouldRouteSyncRefusal() throws {
    let cloudKit = try #require(
      try UITestMode(arguments: ["-ShadowUITest", "-ShadowUITestSync", "cloudkit", "-ShadowUITestZone", "uitest-run", "-ShadowUITestRunID", "run"]))

    #expect(SyncRuntimes.uiTestRefusal(in: cloudKit) == .cloudKitSyncUnavailable)
    #expect(SyncRuntimes.uiTestRefusal(in: mode) == nil)
    #expect(SyncRuntimes.uiTestRefusal(in: nil) == nil)
  }

  @Test("should keep the recovery record in the .uitest suite in UI-test mode")
  func shouldRouteRecoveryRecord() throws {
    defer { clean() }
    let vault = try #require(VaultID("vault-1"))
    let own = try #require(UserDefaults(suiteName: ownSuiteName))

    RecoveryPhraseRecord(identity: identity, defaults: .standard, in: mode).save("recipient", for: vault)
    RecoveryPhraseRecord(identity: identity, defaults: own, in: nil).declineOffer(for: vault)

    #expect(persisted(suiteName)[identity.recoveryRecipientKeyPrefix + vault.rawValue] as? String == "recipient")
    #expect(persisted(ownSuiteName)[identity.recoveryOfferDeclinedKeyPrefix + vault.rawValue] as? Bool == true)
    #expect(UserDefaults.standard.object(forKey: identity.recoveryRecipientKeyPrefix + vault.rawValue) == nil)
  }

  @Test("should refuse every call on the shell's real keychain stores in a UI-test process")
  func shouldRefuseRealKeychainStores() throws {
    let stores = SyncSecureStores.keychain(app: identity.id, sharedAccessGroup: nil)
    let real: [any SecureStore] = [AIServices.keychain(identity: identity), stores.ring, stores.credentials, stores.marker, stores.tokens]

    try UITestKeychainGuard.$process.withValue(UITestProcess(arguments: ["-ShadowUITest"])) {
      for store in real {
        #expect(throws: SecureStoreError.refusedInUITest) { try store.setString("secret", forKey: "item") }
        #expect(throws: SecureStoreError.refusedInUITest) { try store.data(forKey: "item") }
      }
    }
  }

  private func key(_ name: String) -> String { "\(identity.id).\(name)" }

  private func persisted(_ suite: String) -> [String: Any] {
    UserDefaults.standard.persistentDomain(forName: suite) ?? [:]
  }

  private func assertStandardUntouched() {
    for name in ["nil", "standard", "own", "bundle"] { #expect(UserDefaults.standard.object(forKey: key(name)) == nil, "\(name)") }
  }

  private func clean() {
    for name in [suiteName, ownSuiteName] { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
  }

  private static func keychainItem(_ store: KeychainStore, key: String) -> Data? {
    (try? store.data(forKey: key)) ?? nil
  }
}
