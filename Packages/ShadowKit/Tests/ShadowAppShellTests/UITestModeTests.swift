import Foundation
import ShadowAI
import ShadowCore
import ShadowKeychain
import ShadowSyncRuntime
import SwiftUI
import Testing

@testable import ShadowAppShell

/// Each test is an app of its own: an identity named for the test, so its `.uitest` suites and keychain services are its own, and its own temporary
/// directory.
private struct UITestApp {
  let identity: AppIdentity
  let temporaryDirectory = FileManager.default.temporaryDirectory.appending(path: "UITestModeTests-\(UUID().uuidString)", directoryHint: .isDirectory)

  init(_ name: String) {
    identity = AppIdentity(
      id: "com.shadow.apps.uitestmodetests.\(name)", displayName: "UI Test Mode", vaultNoun: "library", vaultTitle: "Library", exampleBucketName: "my-notes")
  }

  var suiteName: String { identity.id + ".uitest" }
  var demoSuiteName: String { suiteName + ".demo" }

  func launch(_ arguments: [String]) throws -> UITestMode {
    guard let mode = try UITestMode(arguments: arguments, temporaryDirectory: temporaryDirectory) else { throw UITestAppError.notInUITestMode }
    return mode
  }

  func persisted(_ suite: String) -> [String: Any] {
    UserDefaults.standard.persistentDomain(forName: suite) ?? [:]
  }

  func cleanUp() {
    for name in [suiteName, demoSuiteName] { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
    try? FileManager.default.removeItem(at: temporaryDirectory)
  }
}

private enum UITestAppError: Error {
  case notInUITestMode
}

@Suite("UITestMode", TestTimeLimit.quick)
struct UITestModeTests {
  private static let disk = ["-ShadowUITest", "-ShadowUITestVault", "disk", "-ShadowUITestRunID"]

  @Test("should stay off without a UI-test argument, as in this test process")
  func shouldStayOffWithoutTheFlag() throws {
    #expect(UITestMode.current == nil)
    #expect(try UITestMode(arguments: ["/path/to/app", "-ShadowDemo", "-AppleLanguages", "(en)"]) == nil)
  }

  @Test("should run a bare -ShadowUITest with a memory vault, inert sync, the device clock and no animations")
  func shouldParseTheBareFlag() throws {
    let mode = try #require(try UITestMode(arguments: ["/path/to/app", "-ShadowUITest", "-ShadowDemo"]))

    #expect(mode.options.vault == .memory)
    #expect(mode.options.sync == .inert)
    #expect(mode.options.clock == .system)
    #expect(mode.options.animations == .off)
    #expect(mode.timeZone == nil)
    #expect(mode.colorScheme == nil)
    #expect(mode.requiresOfflineAI)
  }

  @Test("should refuse invalid options with the contract's code, and UI-test flags given without -ShadowUITest")
  func shouldRefuseInvalidOptions() {
    #expect(throws: UITestLaunchError.invalidValue(flag: "-ShadowUITestVault", value: "bogus")) {
      try UITestMode(arguments: ["-ShadowUITest", "-ShadowUITestVault", "bogus"])
    }
    #expect(throws: UITestLaunchError.notRequested) { try UITestMode(arguments: ["-ShadowUITestScenario", "fresh"]) }
    #expect(throws: UITestLaunchError.unknownFlag("-ShadowUITestBogus")) { try UITestMode(arguments: ["-ShadowUITest", "-ShadowUITestBogus", "x"]) }
    #expect(UITestMode.failureMessage(UITestLaunchError.diskVaultWithoutRunID).contains("uitest-launch.disk-vault-without-run-id"))
  }

  @Test("should let this ordinary test process through the launch check")
  func shouldValidateThisLaunch() {
    UITestMode.validateLaunch()
    #expect(UITestMode.current == nil)
  }

  @Test("should start UI-test mode only in the .uitest bundle and stop the .uitest bundle outside it, as current decides at launch")
  func shouldGateTheLaunchOnTheBundle() throws {
    let app = UITestApp("bundlegate")
    defer { app.cleanUp() }
    let variant = app.identity.id + ".uitest"

    let mode = try #require(try UITestMode.launch(UITestProcess(arguments: ["-ShadowUITest"], bundleIdentifier: variant), temporaryDirectory: app.temporaryDirectory))
    #expect(mode.options.vault == .memory)
    #expect(mode.defaults(for: app.identity) === UserDefaults.standard, "the suite is the variant's own domain, which UserDefaults(suiteName:) refuses")
    #expect(try app.launch(["-ShadowUITest"]).defaults(for: app.identity) !== UserDefaults.standard)
    #expect(throws: UITestLaunchError.notUITestBundle(app.identity.id)) {
      try UITestMode.launch(UITestProcess(arguments: ["-ShadowUITest"], bundleIdentifier: app.identity.id), temporaryDirectory: app.temporaryDirectory)
    }
    #expect(throws: UITestLaunchError.uiTestBundleOutsideUITest(variant)) {
      try UITestMode.launch(UITestProcess(arguments: ["/path/to/app"], bundleIdentifier: variant), temporaryDirectory: app.temporaryDirectory)
    }
    #expect(try UITestMode.launch(UITestProcess(arguments: [], bundleIdentifier: variant, isHostedByTests: true), temporaryDirectory: app.temporaryDirectory) == nil)
    #expect(UITestMode.failureMessage(UITestLaunchError.notUITestBundle(app.identity.id)).contains("uitest-launch.not-uitest-bundle"))
  }

  @Test("should map the appearance, the time zone and the clock from the options")
  func shouldMapPresentationOptions() throws {
    let mode = try #require(
      try UITestMode(arguments: ["-ShadowUITest", "-ShadowUITestAppearance", "dark", "-ShadowUITestTimeZone", "Europe/Berlin", "-ShadowUITestNow", "2026-06-15T08:00:00Z"]))

    #expect(mode.colorScheme == .dark)
    #expect(mode.timeZone == TimeZone(identifier: "Europe/Berlin"))
    #expect(mode.clock.now() == Date(timeIntervalSince1970: 1_781_510_400))
  }

  @Test("should refuse to start CloudKit sync, which UI tests cannot use yet, and allow inert sync")
  func shouldRefuseCloudKitSync() throws {
    let app = UITestApp("cloudkit")
    let cloudKit = try app.launch(["-ShadowUITest", "-ShadowUITestSync", "cloudkit", "-ShadowUITestZone", "uitest-run", "-ShadowUITestRunID", "run"])
    let paused = try app.launch(["-ShadowUITest", "-ShadowUITestSync", "cloudkit-paused", "-ShadowUITestZone", "uitest-run", "-ShadowUITestRunID", "run"])

    #expect(throws: UITestModeError.cloudKitSyncUnavailable) { try cloudKit.requireInertSync() }
    #expect(throws: UITestModeError.cloudKitSyncUnavailable) { try paused.requireInertSync() }
    try app.launch(["-ShadowUITest"]).requireInertSync()
    #expect(UITestModeError.cloudKitSyncUnavailable.code == "uitest-mode.cloudkit-sync-unavailable")
  }

  @Test("should give the shell the .uitest suite in place of whatever defaults it is handed, the standard domain among them")
  func shouldReplaceEveryGivenDefaults() throws {
    let app = UITestApp("standard")
    let ownName = "\(app.identity.id).previews"
    defer {
      app.cleanUp()
      UserDefaults(suiteName: ownName)?.removePersistentDomain(forName: ownName)
    }
    let mode = try app.launch(["-ShadowUITest"])
    let key = "\(app.identity.id).sentinel"
    let given: [UserDefaults?] = [nil, .standard, UserDefaults(), try #require(UserDefaults(suiteName: ownName))]

    for (index, defaults) in given.enumerated() {
      let resolved = AppDefaults.resolve(defaults, for: app.identity, in: mode)
      #expect(resolved !== UserDefaults.standard)
      resolved.set(index, forKey: key)
      #expect(UserDefaults.standard.object(forKey: key) == nil)
    }
    #expect(app.persisted(app.suiteName)[key] as? Int == given.count - 1)
    #expect(app.persisted(ownName).isEmpty)
    #expect(mode.demoDefaultsSuiteName(for: app.identity) == app.demoSuiteName)
  }

  @Test("should wipe the .uitest suites on every launch of a memory vault and on no other suite, but not twice in one process")
  func shouldWipeSuitesOnEachMemoryLaunch() throws {
    let app = UITestApp("memory-wipe")
    let sentinelSuite = "\(app.identity.id).sentinel-suite"
    defer {
      app.cleanUp()
      UserDefaults(suiteName: sentinelSuite)?.removePersistentDomain(forName: sentinelSuite)
    }
    UserDefaults(suiteName: sentinelSuite)?.set("kept", forKey: "sentinel")
    UserDefaults(suiteName: app.suiteName)?.set("stale", forKey: "left")
    UserDefaults(suiteName: app.demoSuiteName)?.set("stale", forKey: "left")

    let first = try app.launch(["-ShadowUITest"])
    let defaults = first.defaults(for: app.identity)
    #expect(defaults.object(forKey: "left") == nil)
    #expect(app.persisted(app.demoSuiteName).isEmpty)
    #expect(app.persisted(sentinelSuite)["sentinel"] as? String == "kept")

    defaults.set("written", forKey: "during")
    #expect(first.defaults(for: app.identity).string(forKey: "during") == "written")

    let relaunched = try app.launch(["-ShadowUITest"])
    let demoSuite = try #require(UserDefaults(suiteName: relaunched.demoDefaultsSuiteName(for: app.identity)))
    demoSuite.set("chosen", forKey: "demo-choice")
    #expect(relaunched.defaults(for: app.identity).object(forKey: "during") == nil)
    #expect(demoSuite.string(forKey: "demo-choice") == "chosen")
    #expect(try relaunched.vaultDirectory(for: app.identity) == nil)
  }

  @Test("should wipe a disk vault and the suites on a run's first launch and keep both across its relaunches")
  func shouldKeepADiskVaultForItsRun() throws {
    let app = UITestApp("disk-run")
    defer { app.cleanUp() }

    let first = try app.launch(Self.disk + ["run-a"])
    let directory = try #require(try first.vaultDirectory(for: app.identity))
    #expect(directory.standardizedFileURL.path().hasPrefix(app.temporaryDirectory.standardizedFileURL.path()))
    #expect(directory.lastPathComponent == "run-a")
    try Data("vault".utf8).write(to: directory.appending(path: "vault.sqlite"))
    first.defaults(for: app.identity).set("kept", forKey: "choice")

    let relaunched = try app.launch(Self.disk + ["run-a"])
    #expect(relaunched.defaults(for: app.identity).string(forKey: "choice") == "kept")
    let again = try #require(try relaunched.vaultDirectory(for: app.identity))
    #expect(FileManager.default.fileExists(atPath: again.appending(path: "vault.sqlite").path(percentEncoded: false)))

    let memory = try app.launch(["-ShadowUITest"])
    _ = memory.defaults(for: app.identity)
    #expect(FileManager.default.fileExists(atPath: again.appending(path: "vault.sqlite").path(percentEncoded: false)))

    let next = try app.launch(Self.disk + ["run-b"])
    let fresh = try #require(try next.vaultDirectory(for: app.identity))
    #expect(fresh.lastPathComponent == "run-b")
    #expect(!FileManager.default.fileExists(atPath: directory.path(percentEncoded: false)))
    #expect(try FileManager.default.contentsOfDirectory(atPath: fresh.path(percentEncoded: false)).isEmpty)
    #expect(next.defaults(for: app.identity).object(forKey: "choice") == nil)
  }

  @Test("should give each vault key of a run a directory of its own, kept across its relaunches and wiped with the suites when the next key opens")
  func shouldKeepAKeyedDiskVaultForItsFlow() throws {
    let app = UITestApp("disk-keys")
    defer { app.cleanUp() }
    let keyed = { (key: String) in Self.disk + ["run-a", "-ShadowUITestVaultKey", key] }

    let first = try app.launch(keyed("memoir.close.a"))
    let directory = try #require(try first.vaultDirectory(for: app.identity))
    #expect(directory.lastPathComponent == "memoir.close.a")
    #expect(directory.deletingLastPathComponent().lastPathComponent == "run-a")
    try Data("vault".utf8).write(to: directory.appending(path: "vault.sqlite"))
    first.defaults(for: app.identity).set("kept", forKey: "choice")

    let relaunched = try app.launch(keyed("memoir.close.a"))
    #expect(relaunched.defaults(for: app.identity).string(forKey: "choice") == "kept")
    #expect(try relaunched.vaultDirectory(for: app.identity) == directory)
    #expect(FileManager.default.fileExists(atPath: directory.appending(path: "vault.sqlite").path(percentEncoded: false)))

    let next = try app.launch(keyed("memoir.close.b"))
    let other = try #require(try next.vaultDirectory(for: app.identity))
    #expect(other != directory)
    #expect(other.lastPathComponent == "memoir.close.b")
    #expect(!FileManager.default.fileExists(atPath: directory.path(percentEncoded: false)))
    #expect(try FileManager.default.contentsOfDirectory(atPath: other.path(percentEncoded: false)).isEmpty)
    #expect(next.defaults(for: app.identity).object(forKey: "choice") == nil)

    let unkeyed = try app.launch(Self.disk + ["run-a"])
    let run = try #require(try unkeyed.vaultDirectory(for: app.identity))
    #expect(run.lastPathComponent == "run-a")
    #expect(!FileManager.default.fileExists(atPath: other.path(percentEncoded: false)))
  }

  @Test("should wipe again when a launch stopped before recording its run")
  func shouldWipeAfterAnUnrecordedLaunch() throws {
    let app = UITestApp("unrecorded")
    defer { app.cleanUp() }
    let first = try app.launch(Self.disk + ["run-a"])
    let directory = try #require(try first.vaultDirectory(for: app.identity))
    try Data("vault".utf8).write(to: directory.appending(path: "vault.sqlite"))
    try FileManager.default.removeItem(at: first.root(for: app.identity).appending(path: UITestMode.runMarkerName))

    let relaunched = try app.launch(Self.disk + ["run-a"])
    let again = try #require(try relaunched.vaultDirectory(for: app.identity))

    #expect(!FileManager.default.fileExists(atPath: again.appending(path: "vault.sqlite").path(percentEncoded: false)))
  }

  @Test("should keep its run marker apart from a run directory, even for a run named like the marker once was")
  func shouldKeepTheMarkerApart() throws {
    let app = UITestApp("marker")
    defer { app.cleanUp() }
    let first = try app.launch(Self.disk + ["run-id"])
    let directory = try #require(try first.vaultDirectory(for: app.identity))
    try Data("vault".utf8).write(to: directory.appending(path: "vault.sqlite"))

    let relaunched = try app.launch(Self.disk + ["run-id"])
    let again = try #require(try relaunched.vaultDirectory(for: app.identity))

    #expect(!UITestName.isValid(UITestMode.runMarkerName))
    #expect(FileManager.default.fileExists(atPath: again.appending(path: "vault.sqlite").path(percentEncoded: false)))
  }

  @Test("should keep sync secrets in memory, shared by every store of a service, and write no keychain item")
  func shouldKeepSyncSecretsInMemory() throws {
    let app = UITestApp("sync-secrets")
    let mode = try app.launch(["-ShadowUITest"])

    try mode.syncSecureStores(app: app.identity.id).ring.setString("ring key", forKey: "vault")
    try mode.syncSecureStores(app: app.identity.id).tokens.setString("token", forKey: "onedrive")

    #expect(try mode.syncSecureStores(app: app.identity.id).ring.string(forKey: "vault") == "ring key")
    #expect(try mode.syncSecureStores(app: app.identity.id).marker.allKeys().isEmpty)
    #expect(try app.launch(["-ShadowUITest"]).syncSecureStores(app: app.identity.id).ring.string(forKey: "vault") == nil)
    #expect(Self.keychainItem(service: "\(app.identity.id).sync", key: "vault", scope: .synced(.afterFirstUnlock)) == nil)
    #expect(Self.keychainItem(service: "\(app.identity.id).sync.tokens", key: "onedrive", scope: .device(.afterFirstUnlockThisDeviceOnly)) == nil)
  }

  @MainActor
  @Test("should build live AI with in-memory keys and settings in the .uitest suite, and send nothing")
  func shouldIsolateLiveAI() async throws {
    let app = UITestApp("live-ai")
    defer { app.cleanUp() }
    let mode = try app.launch(["-ShadowUITest"])
    let services = AIServices.live(
      identity: app.identity, disclosures: [.fixtureText], requestGuard: { _ in nil }, offersUnrestrictedModel: false, defaults: .standard, in: mode)
    let credential = try #require(services.keys.makeCredential("sk-ant-test", for: .anthropic))
    try #require(!(services.keys.store is KeychainStore))

    try services.saveKey(credential, for: .anthropic)
    services.update { $0.provider = .openRouter }

    #expect(try mode.secureStore(service: app.identity.aiKeychainService).string(forKey: "ai.anthropic.api-key") == "sk-ant-test")
    #expect(Self.keychainItem(service: app.identity.aiKeychainService, key: "ai.anthropic.api-key", scope: .synced()) == nil)
    #expect(app.persisted(app.suiteName)[app.identity.aiSettingsKey] != nil)
    #expect(UserDefaults.standard.object(forKey: app.identity.aiSettingsKey) == nil)
    #expect(try await services.validate(credential, for: .anthropic) == .unverified(.transport(.notConnectedToInternet)))
  }

  @Test("should hold a frozen clock at its instant and move a running one on with the time since launch")
  func shouldRunTheClock() {
    let instant = Date(timeIntervalSince1970: 1_781_510_400)
    let launchedAt = ContinuousClock.now
    let frozen = UITestClock(.fixed(instant, .frozen), launchedAt: launchedAt) { launchedAt.advanced(by: .seconds(90)) }
    let running = UITestClock(.fixed(instant, .running), launchedAt: launchedAt) { launchedAt.advanced(by: .milliseconds(90_500)) }
    let system = UITestClock(.system, launchedAt: launchedAt)

    #expect(frozen.now() == instant)
    #expect(running.now() == instant.addingTimeInterval(90.5))
    #expect(abs(system.now().timeIntervalSinceNow) < 5)
  }

  /// Reads only; a build without the keychain entitlement answers "not found", which still shows nothing was written.
  private static func keychainItem(service: String, key: String, scope: KeychainStore.Scope) -> Data? {
    (try? KeychainStore(service: service, scope: scope).data(forKey: key)) ?? nil
  }
}
