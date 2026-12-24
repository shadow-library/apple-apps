import Foundation
import ShadowCore
import ShadowStore
import ShadowSync
import ShadowSyncS3
import ShadowTestSupport
import Synchronization
import Testing

@testable import ShadowSyncRuntime

/// An app that starts with sync off and lets its owner choose a storage has no automatic provider.
@Suite("Starting detached", TestTimeLimit.standard)
struct SyncDetachedStartTests {
  /// Hands out `storage` and counts how often a provider was asked for.
  private struct Storage {
    let storage = ControlledProvider()
    let made = Counter()

    func harness(_ keychain: InMemoryKeychain.Device, account: SyncAccountStatus, directory: TemporaryDirectory? = nil, store: VaultStore? = nil) throws -> RuntimeHarness {
      try RuntimeHarness(
        keychain,
        makeProvider: { [storage, made] _ in
          made.increment()
          return storage
        }, account: AccountSwitch(account), directory: directory, store: store, automatic: nil)
    }
  }

  private static func settings(_ kind: SyncProviderKind) throws -> SyncProviderSettings {
    switch kind {
    case .iCloud: RuntimeFixture.iCloud
    case .localFolder: RuntimeFixture.localFolder("detached")
    case .s3: .s3(SyncS3Settings(try S3Configuration(endpoint: try #require(URL(string: "https://s3.example.com")), region: "eu-west-1", bucket: "vaults")))
    case .oneDrive, .googleDrive: try SignInFixture.settings(kind)
    }
  }

  private static func account(_ kind: SyncProviderKind) -> SyncAccountStatus {
    .available(kind.distinguishesAccounts ? SyncAccountBinding(kind: kind, account: "user-one") : nil)
  }

  @Test("should stay off until the owner chooses a storage of any kind, then sync it, on every later launch and on a second device", arguments: SyncProviderKind.allCases)
  func startsDetached(_ kind: SyncProviderKind) async throws {
    let settings = try Self.settings(kind)
    let keychain = InMemoryKeychain()
    let storage = Storage()
    let phone = try storage.harness(keychain.device("phone"), account: Self.account(kind))
    await phone.runtime.start()
    try await phone.write("n1")
    await phone.runtime.foreground()
    await phone.advance(by: .seconds(60))
    #expect(await phone.runtime.currentPhase == .detached)
    #expect(phone.runtime.status == .off)
    #expect(storage.made.value == 0)
    #expect(try phone.directory.locationStore().load() == .firstUse)

    guard case .vault(.ready(let vault)) = try await phone.runtime.attach(settings, choice: .create) else { throw RuntimeFixtureFailure("the vault is not ready") }
    await phone.advance(by: .seconds(60))
    #expect(phone.runtime.status == .upToDate)
    #expect(storage.made.value == 1)
    await phone.runtime.shutdown()

    let relaunched = try storage.harness(keychain.device("phone"), account: Self.account(kind), directory: phone.directory, store: phone.store)
    await relaunched.runtime.start()
    await relaunched.runtime.foreground()
    #expect(await relaunched.runtime.currentPhase == .vault(.ready(vault: vault)))

    let tablet = try storage.harness(keychain.device("tablet"), account: Self.account(kind))
    keychain.deliver()
    await tablet.runtime.start()
    #expect(await tablet.runtime.currentPhase == .detached)
    #expect(try await tablet.runtime.discover(settings) == .found(vault))
    #expect(try await tablet.runtime.attach(settings, choice: .join(vault)) == .vault(.ready(vault: vault)))
    await tablet.advance(by: .seconds(60))
    #expect(try await tablet.titles() == ["n1": "n1"])

    try await relaunched.runtime.detach()
    await relaunched.runtime.shutdown()
    let turnedOff = try storage.harness(keychain.device("phone"), account: Self.account(kind), directory: phone.directory, store: phone.store)
    await turnedOff.runtime.start()
    #expect(await turnedOff.runtime.currentPhase == .detached)
    await turnedOff.runtime.shutdown()
    await tablet.runtime.shutdown()
  }

  @Test("should refuse to attach a kind that tells accounts apart before one is signed in, and save nothing", arguments: SyncProviderKind.allCases)
  func refusesWithoutAccount(_ kind: SyncProviderKind) async throws {
    let settings = try Self.settings(kind)
    let refused = try Storage().harness(InMemoryKeychain().device("phone"), account: .noAccount)
    await #expect(throws: SyncStartupError.noStorageAccount) { try await refused.runtime.attach(settings, choice: .create) }
    #expect(try refused.directory.locationStore().load() == .firstUse)

    guard kind.distinguishesAccounts else { return }
    let unnamed = try Storage().harness(InMemoryKeychain().device("phone"), account: .available(nil))
    await #expect(throws: SyncStartupError.accountUnavailable) { try await unnamed.runtime.attach(settings, choice: .create) }
  }

  @Test("should connect a drive once its owner signed in, wait while they are signed out and go on after they return", arguments: SignInFixture.kinds)
  func followsTheSignIn(_ kind: SyncProviderKind) async throws {
    let device = try SignInDevice()
    let settings = try SignInFixture.settings(kind)
    let storages = Mutex<[SyncAccountBinding: InMemoryStorageProvider]>([:])
    let made = Counter()
    let startup = SyncStartup(
      SyncStartupEnvironment(
        locationStore: try device.directory.locationStore(), stores: device.stores, automatic: nil,
        provider: { settings throws(StorageError) in
          _ = try device.access.provider(for: settings)
          guard case .available(let account?) = device.access.account(for: settings) else { throw .unauthenticated }
          made.increment()
          return storages.withLock { storages in
            let storage = storages[account] ?? InMemoryStorageProvider()
            storages[account] = storage
            return storage
          }
        }, account: { device.access.account(for: $0) }, hasUnlockedSinceBoot: { true }, awaitVaultConfirmation: {}))
    let (ada, bob) = (SignInFixture.binding(kind, "ada"), SignInFixture.binding(kind, "bob"))
    #expect(try await startup.evaluate().phase == .detached)
    await #expect(throws: SyncStartupError.noStorageAccount) { try await startup.attach(settings, choice: .create) }

    try await device.signIn(kind, as: "ada")
    let attached = try await startup.attach(settings, choice: .create)
    let vault = try #require(attached.location?.vault)
    #expect(attached.phase == .vault(.ready(vault: vault)) && attached.location?.account == ada)

    try await device.access.signOut(kind)
    #expect(try await startup.evaluate().phase == .accountUnavailable)
    try await device.signIn(kind, as: "bob")
    #expect(try await startup.evaluate().phase == .accountChanged)
    try await device.signIn(kind, as: "ada", expecting: attached.location?.account)
    #expect(try await startup.evaluate().phase == .vault(.ready(vault: vault)))
    #expect(made.value == 1)

    try await device.signIn(kind, as: "bob")
    #expect(try await startup.discover(settings) == .empty)
    try await startup.detach()
    let moved = try await startup.attach(settings, choice: .create)
    #expect(moved.location?.account == bob && moved.location?.vault != vault)
    #expect(made.value == 2)
    let hints = storages.withLock { [$0[ada], $0[bob]].compactMap(\.self) }
    #expect(try await RuntimeFixture.hint(in: hints[0]) == vault)
    #expect(try await RuntimeFixture.hint(in: hints[1]) == moved.location?.vault)
  }
}
