import Foundation
import MemoirCore
import ShadowAI
import ShadowAppShell
import ShadowCore
import ShadowStore
import ShadowSyncRuntime
import Testing

@testable import Memoir

@MainActor
@Suite("MemoirUITestMode", TestTimeLimit.standard)
struct MemoirUITestModeTests {
  nonisolated private static let instant = Date(timeIntervalSince1970: 1_780_000_000)
  nonisolated private static let tokyo = TimeZone(identifier: "Asia/Tokyo")!
  nonisolated private static let berlin = TimeZone(identifier: "Europe/Berlin")!
  nonisolated private static let june15 = LocalDate(isoString: "2026-06-15")!

  private let scratch = ScratchDefaults()

  private func mode(
    scenario: String? = nil, clock: UITestLaunchOptions.Clock = .system, timeZone: TimeZone? = nil, directory: URL? = nil,
    launchedAt: ContinuousClock.Instant = .now
  ) throws -> MemoirUITestMode {
    let options = try UITestLaunchOptions(
      scenario: scenario, clock: clock, timeZone: timeZone, vault: directory == nil ? .memory : .disk, runID: directory == nil ? nil : "run-1")
    nonisolated(unsafe) let defaults = scratch.defaults
    return try MemoirUITestMode(options: options, defaults: { defaults }, vaultDirectory: { directory }, launchedAt: launchedAt)
  }

  private func temporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: "MemoirUITestModeTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }

  private func opened(_ mode: MemoirUITestMode) async throws -> (MemoirVaultModel, MemoirOpenedVault) {
    let vault = MemoirVaultModel.live(in: mode)
    await vault.open()
    if let failure = vault.failure { Issue.record("the vault did not open: \(failure.code)") }
    return (vault, try #require(vault.opened))
  }

  @Test("should leave every decision the owner's when the launch is no UI test")
  func shouldLeaveEveryDecisionTheOwnersWithoutAUITest() throws {
    let wall = Self.instant.addingTimeInterval(42)
    let clock = MemoirClock.launch(wallClock: { wall }, deviceZone: { Self.tokyo }, in: nil)

    #expect(clock.now() == wall)
    #expect(clock.deviceZone() == Self.tokyo)
    #expect(try MemoirVaultOpener.appLocation(in: nil) == MemoirVaultOpener.ownerLocation())
    #expect(MemoirDeviceDefaults.suite(in: nil) === UserDefaults.standard)
    #expect(MemoirTemporaryFolder.name("exports", in: nil) == "com.shadow.apps.memoir.exports")
    #expect(AIServices.memoirApp(in: nil, defaults: scratch.defaults).isDemo == false)
    #expect(MemoirRates.liveClient(in: nil) is FrankfurterRatesClient)
    #expect(MemoirUITestMode.current == nil, "a hosted test is launched without -ShadowUITest")
  }

  @Test("should take the launch's frozen instant and zone over the wall clock and the device's zone")
  func shouldTakeTheLaunchsFrozenInstantAndZone() throws {
    let mode = try mode(clock: .fixed(Self.instant, .frozen), timeZone: Self.tokyo)
    let clock = MemoirClock.launch(wallClock: { Date() }, deviceZone: { Self.berlin }, in: mode)

    #expect(clock.now() == Self.instant)
    #expect(clock.now() == Self.instant)
    #expect(clock.deviceZone() == Self.tokyo)
  }

  @Test("should run the clock on from the launch's instant by the time since launch")
  func shouldRunTheClockOnFromTheLaunchsInstant() throws {
    let mode = try mode(clock: .fixed(Self.instant, .running), launchedAt: .now - .seconds(5))
    let now = MemoirClock.launch(wallClock: { Date() }, deviceZone: { Self.berlin }, in: mode).now()

    #expect(now >= Self.instant.addingTimeInterval(5))
    #expect(now < Self.instant.addingTimeInterval(60))
  }

  @Test("should keep the wall clock and the device's zone when the launch fixes neither and names no scenario")
  func shouldKeepTheWallClockWithoutAnInstantOrAScenario() throws {
    let wall = Self.instant.addingTimeInterval(7)
    let clock = MemoirClock.launch(wallClock: { wall }, deviceZone: { Self.berlin }, in: try mode())

    #expect(clock.now() == wall)
    #expect(clock.deviceZone() == Self.berlin)
  }

  @Test("should take a scenario's anchor, clock and zone when the launch names none", arguments: MemoirUITestScenario.allCases)
  func shouldTakeAScenariosAnchorClockAndZone(_ scenario: MemoirUITestScenario) throws {
    let mode = try mode(scenario: scenario.rawValue)
    let clock = MemoirClock.launch(wallClock: { Date() }, deviceZone: { Self.tokyo }, in: mode)
    let now = clock.now()

    #expect(mode.scenario == scenario)
    #expect(clock.deviceZone() == scenario.timeZone)
    switch scenario.clock {
    case .frozen: #expect(now == scenario.anchor)
    case .running: #expect(now >= scenario.anchor && now < scenario.anchor.addingTimeInterval(60))
    }
  }

  @Test("should prefer the launch's instant and zone over its scenario's")
  func shouldPreferTheLaunchsInstantAndZoneOverTheScenarios() throws {
    let mode = try mode(scenario: MemoirUITestScenario.dayTurn.rawValue, clock: .fixed(Self.instant, .frozen), timeZone: Self.tokyo)
    let clock = MemoirClock.launch(wallClock: { Date() }, deviceZone: { Self.berlin }, in: mode)

    #expect(clock.now() == Self.instant)
    #expect(clock.deviceZone() == Self.tokyo)
  }

  @Test("should refuse a scenario Memoir does not have with the launch's invalid-value error")
  func shouldRefuseAnUnknownScenario() {
    #expect(throws: UITestLaunchError.invalidValue(flag: "-ShadowUITestScenario", value: "no-such-scenario")) {
      try mode(scenario: "no-such-scenario")
    }
  }

  @Test("should open a memory vault in memory and a disk vault in the run's directory, never the owner's")
  func shouldOpenTheUITestVaultsLocation() throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }

    #expect(try MemoirVaultOpener.appLocation(in: try mode()) == .inMemory)
    #expect(try MemoirVaultOpener.appLocation(in: try mode(directory: directory)) == .vault(try MemoirVault(directory: directory)))
  }

  @Test("should report a run directory the shell could not make as an unavailable location")
  func shouldReportAnUnavailableRunDirectory() throws {
    let options = try UITestLaunchOptions(vault: .disk, runID: "run-1")
    nonisolated(unsafe) let defaults = scratch.defaults
    let mode = try MemoirUITestMode(
      options: options, defaults: { defaults }, vaultDirectory: { () throws(VaultOpenError) in throw .locationUnavailable("no temporary directory") })

    #expect {
      try MemoirVaultOpener.appLocation(in: mode)
    } throws: { error in
      guard case .locationUnavailable = error as? MemoirVaultOpenError else { return false }
      return true
    }
  }

  @Test("should keep every device choice of the owner's vault in the UI-test suite, never in the standard defaults")
  func shouldKeepDeviceChoicesInTheUITestSuite() throws {
    let mode = try mode()
    let context = try MemoirScreenContext.inMemory()
    let withdrawn = UUID()

    try MemoirUITestMode.$current.withValue(mode) { () throws in
      try #require(MemoirDeviceDefaults.suite === scratch.defaults, "a routing regression must stop here, before the owner's defaults are written")
      try #require(context.defaults === scratch.defaults)
      RatesDeviceSetting().set(false)
      ReminderDeviceSetting(remindsByDefault: false).set(true)
      ComingBackDismissal(defaults: context.defaults).dismiss(on: Self.june15)
      WithdrawalAcknowledgements(defaults: context.defaults).acknowledge([withdrawn])
      MoneyCloseAcknowledgements(defaults: context.defaults).acknowledge([])
      HealthPreferences().metrics = [.steps]
      WeightUnitPreference().unit = .pounds
    }

    let suite = scratch.defaults
    #expect(suite.object(forKey: RatesDeviceSetting.key) as? Bool == false)
    #expect(suite.object(forKey: ReminderDeviceSetting.key) as? Bool == true)
    #expect(suite.string(forKey: ComingBackDismissal.key) == Self.june15.isoString)
    #expect(suite.stringArray(forKey: WithdrawalAcknowledgements.key) == [withdrawn.uuidString])
    #expect(suite.stringArray(forKey: MoneyCloseAcknowledgements.key) == [])
    #expect(suite.stringArray(forKey: HealthPreferences.key) == [BuiltinMetric.steps.rawValue])
    #expect(suite.string(forKey: WeightUnitPreference.key) == WeightUnit.pounds.rawValue)
    #expect(Set(MemoirDeviceDefaults(defaults: suite).forget()).isSuperset(of: [RatesDeviceSetting.key, ReminderDeviceSetting.key, HealthPreferences.key]))
  }

  @Test("should answer with a scripted AI of the owner's route, fetch no rates, schedule no reminder, read no Health and keep its own temporary folders")
  func shouldHoldEveryOutsideEffectBack() async throws {
    let mode = try mode()
    let health = HealthEnvironment.live(in: mode)

    let ai = AIServices.memoirApp(in: mode)
    #expect(!ai.isDemo && ai.hasUsableProvider && ai.settings.provider == .anthropic)
    await #expect(throws: RatesClientError.unavailable("a UI test fetches no exchange rates")) {
      try await MemoirRates.liveClient(in: mode).rates(for: [], on: Self.june15)
    }
    #expect(ReminderScheduler.liveNotifications(in: mode) is InertReminderNotifications)
    #expect(!health.canRead)
    #expect(health.source == nil)
    #expect(health.availability != .available)
    #expect(MemoirTemporaryFolder.name("exports", in: mode) == "com.shadow.apps.memoir.uitest.exports")
    #expect(MemoirTemporaryFolder.name("restores", in: mode) == "com.shadow.apps.memoir.uitest.restores")
  }

  @Test("should take the launch's clock, zone, memory vault, scripted AI and held-back effects at every entry point the app calls")
  func shouldTakeTheLaunchAtEveryEntryPoint() throws {
    let mode = try mode(clock: .fixed(Self.instant, .frozen), timeZone: Self.tokyo)

    try MemoirUITestMode.$current.withValue(mode) { () throws in
      let clock = MemoirClock.launch(wallClock: { Date() }, deviceZone: { Self.berlin })
      #expect(clock.now() == Self.instant)
      #expect(clock.deviceZone() == Self.tokyo)
      #expect(try MemoirVaultOpener.appLocation() == .inMemory)
      #expect(MemoirExports.live.directory.lastPathComponent == "com.shadow.apps.memoir.uitest.exports")
      #expect(MemoirRestores.live.directory.lastPathComponent == "com.shadow.apps.memoir.uitest.restores")
      #expect(!AIServices.memoirApp().isDemo)
      #expect(MemoirRates.liveClient() is UITestRatesClient)
      #expect(ReminderScheduler.liveNotifications() is InertReminderNotifications)
      #expect(!HealthEnvironment.live().canRead)
      #expect(HealthEnvironment.live().source == nil)
    }
  }

  @Test("should build the restore archive of its scenario in the UI test's own temporary folder, and read it back as a restore preview")
  func shouldBuildTheRestoreArchive() async throws {
    defer { try? FileManager.default.removeItem(at: MemoirUITestRestoreSource.directory) }
    let restores = MemoirRestores(directory: try temporaryDirectory())
    defer { restores.clear() }

    let archive = try await MemoirUITestRestoreSource.archive(appVersion: "1.0").get()
    let preview = try await MemoirImporter.read(archive, into: restores)

    #expect(archive.deletingLastPathComponent() == MemoirUITestRestoreSource.directory)
    #expect(MemoirUITestRestoreSource.directory.lastPathComponent == "com.shadow.apps.memoir.uitest.restore-source")
    #expect(preview.appVersion == "1.0")
    #expect((preview.entries[.main] ?? 0) > 0)
  }

  @Test("should open the app's vault in the run's directory for a disk vault")
  func shouldOpenTheAppsVaultInTheRunsDirectory() throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }

    try MemoirUITestMode.$current.withValue(try mode(directory: directory)) { () throws in
      #expect(try MemoirVaultOpener.appLocation() == .vault(try MemoirVault(directory: directory)))
    }
  }

  @Test("should seed the scenario through the app's own vault model")
  func shouldSeedThroughTheAppsVaultModel() async throws {
    let mode = try mode(scenario: MemoirUITestScenario.everythingDefault.rawValue)

    try await MemoirUITestMode.$current.withValue(mode) {
      let vault = MemoirVaultModel.live()
      await vault.open()
      let opened = try #require(vault.opened)
      #expect(try await MemoirUITestScenario.isSeeded(opened.stores))
      #expect(try await MemoirScreenContext(opened).today().date == Self.june15)
    }
  }

  @Test("should delete the run's vault, the UI-test suite's choices and the UI test's waiting exports through the deletion's own defaults")
  func shouldDeleteOnlyTheUITestsVault() async throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let vaultDirectory = try MemoirVault(directory: directory).databaseURL(.main).deletingLastPathComponent()
    let sentinel = vaultDirectory.appending(path: "sentinel")

    try await MemoirUITestMode.$current.withValue(try mode(directory: directory)) {
      try #require(MemoirDeviceDefaults.suite === scratch.defaults, "a routing regression must stop here, before the owner's defaults are written")
      try #require(MemoirExports.live.directory.lastPathComponent == "com.shadow.apps.memoir.uitest.exports")
      try #require(try MemoirVaultOpener.appLocation() == .vault(try MemoirVault(directory: directory)))
      let vault = MemoirVaultModel.live()
      await vault.open()
      let first = try #require(vault.opened)
      try Data().write(to: sentinel)
      RatesDeviceSetting().set(false)
      let waiting = MemoirExports.live.directory
      try FileManager.default.createDirectory(at: waiting, withIntermediateDirectories: true)
      try Data().write(to: waiting.appending(path: "archive.zip"))
      let deletion = MemoirVaultDeletion(
        vault: vault, sync: SyncRuntimes(identity: .memoir, factory: nil), dayTurns: MemoirDayTurns(center: NotificationCenter(), clockChanges: []),
        reminders: ReminderScheduler(notifications: InertReminderNotifications(), setting: ReminderDeviceSetting(remindsByDefault: false), restartOn: []),
        insights: MemoirInsights(ai: AIServices.memoirApp(), trustedClock: nil)
      ) {}

      try await deletion.delete()

      #expect(deletion.notice == .erased)
      #expect(try #require(vault.opened).stores.main !== first.stores.main)
      #expect(!FileManager.default.fileExists(atPath: sentinel.path(percentEncoded: false)))
      #expect(!FileManager.default.fileExists(atPath: waiting.path(percentEncoded: false)))
      #expect(scratch.defaults.object(forKey: RatesDeviceSetting.key) == nil)
    }
  }

  @Test("should refuse to open a run's disk vault seeded with another scenario, showing why")
  func shouldRefuseAnotherScenariosDiskVault() async throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    _ = try await opened(try mode(scenario: MemoirUITestScenario.everythingDefault.rawValue, directory: directory))

    let vault = MemoirVaultModel.live(in: try mode(scenario: MemoirUITestScenario.moneyHistory.rawValue, directory: directory))
    await vault.open()

    guard case .openFailed(let reason)? = vault.failure else {
      Issue.record("the vault opened as another scenario")
      return
    }
    #expect(reason.hasPrefix("memoir_uitest.other_scenario"))
    let location = MemoirVaultLocation.vault(try MemoirVault(directory: directory))
    let reopened = try await MemoirVaultOpener.open(location, appVersion: "1")
    await #expect(throws: MemoirScenarioSeedingError.otherScenario(seeded: "everything-default", requested: "money-history")) {
      try await MemoirScenarioSeeding(.moneyHistory).seed(reopened, at: location)
    }
    try await MemoirScenarioSeeding(.everythingDefault).seed(reopened, at: location)
  }

  @Test("should seed the scenario before the vault is ready, on the scenario's day, as the owner's vault")
  func shouldSeedTheScenarioBeforeTheVaultIsReady() async throws {
    let (_, opened) = try await opened(try mode(scenario: MemoirUITestScenario.everythingDefault.rawValue))

    #expect(try await MemoirUITestScenario.isSeeded(opened.stores))
    #expect(try await MemoirScreenContext(opened).today().date == Self.june15)
    #expect(!opened.isDemo)
  }

  @Test("should seed nothing for the fresh scenario, so onboarding shows")
  func shouldSeedNothingForTheFreshScenario() async throws {
    let (_, opened) = try await opened(try mode(scenario: MemoirUITestScenario.fresh.rawValue))

    #expect(try await !MemoirUITestScenario.isSeeded(opened.stores))
  }

  @Test("should not seed a vault deleted and opened again in the same process")
  func shouldNotSeedAVaultOpenedAgain() async throws {
    let (vault, first) = try await opened(try mode(scenario: MemoirUITestScenario.everythingDefault.rawValue))
    await vault.reopen {}
    let second = try #require(vault.opened)

    #expect(first.stores.main !== second.stores.main)
    #expect(try await !MemoirUITestScenario.isSeeded(second.stores))
  }

  @Test("should not seed a disk vault again on a relaunch of the same run, even once its stores were deleted")
  func shouldSeedADiskVaultOncePerRun() async throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let (_, first) = try await opened(try mode(scenario: MemoirUITestScenario.everythingDefault.rawValue, directory: directory))
    #expect(try await MemoirUITestScenario.isSeeded(first.stores))
    let vault = try MemoirVault(directory: directory)
    for kind in MemoirStoreKind.allCases {
      try first.stores.store(kind).close()
      try FileManager.default.removeItem(at: vault.databaseURL(kind).deletingLastPathComponent())
    }

    let (_, relaunched) = try await opened(try mode(scenario: MemoirUITestScenario.everythingDefault.rawValue, directory: directory))

    #expect(FileManager.default.fileExists(atPath: vault.databaseURL(.main).path(percentEncoded: false)))
    #expect(try await !MemoirUITestScenario.isSeeded(relaunched.stores))
  }

  @Test("should close the period-due scenario's ended month on the first foreground, as for the owner's vault")
  func shouldCloseThePeriodDueScenarioOnTheFirstForeground() async throws {
    let (_, opened) = try await opened(try mode(scenario: MemoirUITestScenario.periodDue.rawValue))
    let today = try await MemoirScreenContext(opened).today().date
    #expect(try await !BudgetCloseReads.closable(in: opened.stores, today: today, now: opened.clock.now()).isEmpty)
    let closer = BudgetPeriodCloser()

    closer.follow(opened)
    await closer.phaseChanged(isActive: true)?.value

    #expect(try await BudgetCloseReads.closable(in: opened.stores, today: today, now: opened.clock.now()).isEmpty)
  }
}
