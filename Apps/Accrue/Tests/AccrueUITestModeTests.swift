import AccrueCore
import Foundation
import ShadowAI
import ShadowAppShell
import ShadowCore
import ShadowStore
import ShadowSyncRuntime
import Testing

@testable import Accrue

@MainActor
@Suite("AccrueUITestMode", TestTimeLimit.standard)
struct AccrueUITestModeTests {
  nonisolated private static let instant = Date(timeIntervalSince1970: 1_780_000_000)
  nonisolated private static let tokyo = TimeZone(identifier: "Asia/Tokyo")!
  nonisolated private static let berlin = TimeZone(identifier: "Europe/Berlin")!
  nonisolated private static let june15 = LocalDate(isoString: "2026-06-15")!

  private let scratch = ScratchDefaults()

  private func mode(
    scenario: String? = nil, clock: UITestLaunchOptions.Clock = .system, timeZone: TimeZone? = nil, directory: URL? = nil,
    launchedAt: ContinuousClock.Instant = .now
  ) throws -> AccrueUITestMode {
    let options = try UITestLaunchOptions(
      scenario: scenario, clock: clock, timeZone: timeZone, vault: directory == nil ? .memory : .disk, runID: directory == nil ? nil : "run-1")
    nonisolated(unsafe) let defaults = scratch.defaults
    return try AccrueUITestMode(options: options, defaults: { defaults }, vaultDirectory: { directory }, launchedAt: launchedAt)
  }

  private func temporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: "AccrueUITestModeTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }

  private func opened(_ mode: AccrueUITestMode) async throws -> (AccrueVaultModel, AccrueOpenedVault) {
    let vault = AccrueVaultModel.live(in: mode)
    await vault.open()
    if let failure = vault.failure { Issue.record("the vault did not open: \(failure.code)") }
    return (vault, try #require(vault.opened))
  }

  @Test("should leave every decision the owner's when the launch is no UI test")
  func shouldLeaveEveryDecisionTheOwnersWithoutAUITest() throws {
    let wall = Self.instant.addingTimeInterval(42)
    let clock = AccrueClock.launch(wallClock: { wall }, deviceZone: { Self.tokyo }, in: nil)

    #expect(clock.now() == wall)
    #expect(clock.deviceZone() == Self.tokyo)
    #expect(try AccrueVaultOpener.appLocation(in: nil) == AccrueVaultOpener.ownerLocation())
    #expect(AccrueDeviceDefaults.suite(in: nil) === UserDefaults.standard)
    #expect(AccrueTemporaryFolder.name("exports", in: nil) == "com.shadow.apps.accrue.exports")
    #expect(AIServices.accrueApp(in: nil, defaults: scratch.defaults).isDemo == false)
    #expect(AccrueRates.liveClient(in: nil) is FrankfurterRatesClient)
    #expect(AccrueUITestMode.current == nil, "a hosted test is launched without -ShadowUITest")
  }

  @Test("should take the launch's frozen instant and zone over the wall clock and the device's zone")
  func shouldTakeTheLaunchsFrozenInstantAndZone() throws {
    let mode = try mode(clock: .fixed(Self.instant, .frozen), timeZone: Self.tokyo)
    let clock = AccrueClock.launch(wallClock: { Date() }, deviceZone: { Self.berlin }, in: mode)

    #expect(clock.now() == Self.instant)
    #expect(clock.now() == Self.instant)
    #expect(clock.deviceZone() == Self.tokyo)
  }

  @Test("should run the clock on from the launch's instant by the time since launch")
  func shouldRunTheClockOnFromTheLaunchsInstant() throws {
    let mode = try mode(clock: .fixed(Self.instant, .running), launchedAt: .now - .seconds(5))
    let now = AccrueClock.launch(wallClock: { Date() }, deviceZone: { Self.berlin }, in: mode).now()

    #expect(now >= Self.instant.addingTimeInterval(5))
    #expect(now < Self.instant.addingTimeInterval(60))
  }

  @Test("should keep the wall clock and the device's zone when the launch fixes neither and names no scenario")
  func shouldKeepTheWallClockWithoutAnInstantOrAScenario() throws {
    let wall = Self.instant.addingTimeInterval(7)
    let clock = AccrueClock.launch(wallClock: { wall }, deviceZone: { Self.berlin }, in: try mode())

    #expect(clock.now() == wall)
    #expect(clock.deviceZone() == Self.berlin)
  }

  @Test("should take a scenario's anchor, clock and zone when the launch names none", arguments: AccrueUITestScenario.allCases)
  func shouldTakeAScenariosAnchorClockAndZone(_ scenario: AccrueUITestScenario) throws {
    let mode = try mode(scenario: scenario.rawValue)
    let clock = AccrueClock.launch(wallClock: { Date() }, deviceZone: { Self.tokyo }, in: mode)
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
    let mode = try mode(scenario: AccrueUITestScenario.dayTurn.rawValue, clock: .fixed(Self.instant, .frozen), timeZone: Self.tokyo)
    let clock = AccrueClock.launch(wallClock: { Date() }, deviceZone: { Self.berlin }, in: mode)

    #expect(clock.now() == Self.instant)
    #expect(clock.deviceZone() == Self.tokyo)
  }

  @Test("should refuse a scenario Shadow Accrue does not have with the launch's invalid-value error")
  func shouldRefuseAnUnknownScenario() {
    #expect(throws: UITestLaunchError.invalidValue(flag: "-ShadowUITestScenario", value: "no-such-scenario")) {
      try mode(scenario: "no-such-scenario")
    }
  }

  @Test("should open a memory vault in memory and a disk vault in the run's directory, never the owner's")
  func shouldOpenTheUITestVaultsLocation() throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }

    #expect(try AccrueVaultOpener.appLocation(in: try mode()) == .inMemory)
    #expect(try AccrueVaultOpener.appLocation(in: try mode(directory: directory)) == .vault(try AccrueVault(directory: directory)))
  }

  @Test("should report a run directory the shell could not make as an unavailable location")
  func shouldReportAnUnavailableRunDirectory() throws {
    let options = try UITestLaunchOptions(vault: .disk, runID: "run-1")
    nonisolated(unsafe) let defaults = scratch.defaults
    let mode = try AccrueUITestMode(
      options: options, defaults: { defaults }, vaultDirectory: { () throws(VaultOpenError) in throw .locationUnavailable("no temporary directory") })

    #expect {
      try AccrueVaultOpener.appLocation(in: mode)
    } throws: { error in
      guard case .locationUnavailable = error as? AccrueVaultOpenError else { return false }
      return true
    }
  }

  @Test("should keep every device choice of the owner's vault in the UI-test suite, never in the standard defaults")
  func shouldKeepDeviceChoicesInTheUITestSuite() throws {
    let mode = try mode()
    let context = try AccrueScreenContext.inMemory()

    try AccrueUITestMode.$current.withValue(mode) { () throws in
      try #require(AccrueDeviceDefaults.suite === scratch.defaults, "a routing regression must stop here, before the owner's defaults are written")
      try #require(context.defaults === scratch.defaults)
      RatesDeviceSetting().set(false)
      ReminderDeviceSetting(remindsByDefault: false).set(true)
      AccrueWelcomeRecord(defaults: context.defaults).markSeen()
    }

    let suite = scratch.defaults
    #expect(suite.object(forKey: RatesDeviceSetting.key) as? Bool == false)
    #expect(suite.object(forKey: ReminderDeviceSetting.key) as? Bool == true)
    #expect(AccrueWelcomeRecord(defaults: suite).isSeen)
    #expect(Set(AccrueDeviceDefaults(defaults: suite).forget()).isSuperset(of: [RatesDeviceSetting.key, ReminderDeviceSetting.key, AccrueWelcomeRecord.key]))
  }

  @Test("should answer with a scripted AI of the owner's route, fetch no rates, schedule no reminder and keep its own temporary folders")
  func shouldHoldEveryOutsideEffectBack() async throws {
    let mode = try mode()

    let ai = AIServices.accrueApp(in: mode)
    #expect(!ai.isDemo && ai.hasUsableProvider && ai.settings.provider == .anthropic)
    await #expect(throws: RatesClientError.unavailable("a UI test fetches no exchange rates")) {
      try await AccrueRates.liveClient(in: mode).rates(for: [], on: Self.june15)
    }
    #expect(ReminderScheduler.liveNotifications(in: mode) is InertReminderNotifications)
    #expect(AccrueTemporaryFolder.name("exports", in: mode) == "com.shadow.apps.accrue.uitest.exports")
    #expect(AccrueTemporaryFolder.name("restores", in: mode) == "com.shadow.apps.accrue.uitest.restores")
  }

  @Test("should take the launch's clock, zone, memory vault, scripted AI and held-back effects at every entry point the app calls")
  func shouldTakeTheLaunchAtEveryEntryPoint() throws {
    let mode = try mode(clock: .fixed(Self.instant, .frozen), timeZone: Self.tokyo)

    try AccrueUITestMode.$current.withValue(mode) { () throws in
      let clock = AccrueClock.launch(wallClock: { Date() }, deviceZone: { Self.berlin })
      #expect(clock.now() == Self.instant)
      #expect(clock.deviceZone() == Self.tokyo)
      #expect(try AccrueVaultOpener.appLocation() == .inMemory)
      #expect(AccrueExports.live.directory.lastPathComponent == "com.shadow.apps.accrue.uitest.exports")
      #expect(AccrueRestores.live.directory.lastPathComponent == "com.shadow.apps.accrue.uitest.restores")
      #expect(!AIServices.accrueApp().isDemo)
      #expect(AccrueRates.liveClient() is UITestRatesClient)
      #expect(ReminderScheduler.liveNotifications() is InertReminderNotifications)
    }
  }

  @Test("should build the restore archive of its scenario in the UI test's own temporary folder, and read it back as a restore preview")
  func shouldBuildTheRestoreArchive() async throws {
    defer { try? FileManager.default.removeItem(at: AccrueUITestRestoreSource.directory) }
    let restores = AccrueRestores(directory: try temporaryDirectory())
    defer { restores.clear() }

    let archive = try await AccrueUITestRestoreSource.archive(appVersion: "1.0").get()
    let preview = try await AccrueImporter.read(archive, into: restores)

    #expect(archive.deletingLastPathComponent() == AccrueUITestRestoreSource.directory)
    #expect(AccrueUITestRestoreSource.directory.lastPathComponent == "com.shadow.apps.accrue.uitest.restore-source")
    #expect(preview.appVersion == "1.0")
    #expect(preview.vaultContents.count(.expenses) > 0)
  }

  @Test("should open the app's vault in the run's directory for a disk vault")
  func shouldOpenTheAppsVaultInTheRunsDirectory() throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }

    try AccrueUITestMode.$current.withValue(try mode(directory: directory)) { () throws in
      #expect(try AccrueVaultOpener.appLocation() == .vault(try AccrueVault(directory: directory)))
    }
  }

  @Test("should seed the scenario through the app's own vault model")
  func shouldSeedThroughTheAppsVaultModel() async throws {
    let mode = try mode(scenario: AccrueUITestScenario.everythingDefault.rawValue)

    try await AccrueUITestMode.$current.withValue(mode) {
      let vault = AccrueVaultModel.live()
      await vault.open()
      let opened = try #require(vault.opened)
      #expect(try await AccrueUITestScenario.isSeeded(opened.store))
      #expect(try await AccrueScreenContext(opened).today().date == Self.june15)
    }
  }

  @Test("should delete the run's vault, the UI-test suite's choices and the UI test's waiting exports through the deletion's own defaults")
  func shouldDeleteOnlyTheUITestsVault() async throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let vaultDirectory = try AccrueVault(directory: directory).databaseURL.deletingLastPathComponent()
    let sentinel = vaultDirectory.appending(path: "sentinel")

    try await AccrueUITestMode.$current.withValue(try mode(directory: directory)) {
      try #require(AccrueDeviceDefaults.suite === scratch.defaults, "a routing regression must stop here, before the owner's defaults are written")
      try #require(AccrueExports.live.directory.lastPathComponent == "com.shadow.apps.accrue.uitest.exports")
      try #require(try AccrueVaultOpener.appLocation() == .vault(try AccrueVault(directory: directory)))
      let vault = AccrueVaultModel.live()
      await vault.open()
      let first = try #require(vault.opened)
      try Data().write(to: sentinel)
      RatesDeviceSetting().set(false)
      let waiting = AccrueExports.live.directory
      try FileManager.default.createDirectory(at: waiting, withIntermediateDirectories: true)
      try Data().write(to: waiting.appending(path: "archive.zip"))
      let deletion = AccrueVaultDeletion(
        vault: vault, sync: SyncRuntimes(identity: .accrue, factory: nil),
        reminders: ReminderScheduler(notifications: InertReminderNotifications(), setting: ReminderDeviceSetting(remindsByDefault: false), restartOn: []),
        insights: AccrueInsights(ai: AIServices.accrueApp(), trustedClock: nil)
      ) {}

      try await deletion.delete()

      #expect(deletion.notice == .erased)
      #expect(try #require(vault.opened).store !== first.store)
      #expect(!FileManager.default.fileExists(atPath: sentinel.path(percentEncoded: false)))
      #expect(!FileManager.default.fileExists(atPath: waiting.path(percentEncoded: false)))
      #expect(scratch.defaults.object(forKey: RatesDeviceSetting.key) == nil)
    }
  }

  @Test("should refuse to open a run's disk vault seeded with another scenario, showing why")
  func shouldRefuseAnotherScenariosDiskVault() async throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    _ = try await opened(try mode(scenario: AccrueUITestScenario.everythingDefault.rawValue, directory: directory))

    let vault = AccrueVaultModel.live(in: try mode(scenario: AccrueUITestScenario.moneyHistory.rawValue, directory: directory))
    await vault.open()

    guard case .openFailed(let reason)? = vault.failure else {
      Issue.record("the vault opened as another scenario")
      return
    }
    #expect(reason.hasPrefix("accrue_uitest.other_scenario"))
    let location = AccrueVaultLocation.vault(try AccrueVault(directory: directory))
    let reopened = try await AccrueVaultOpener.open(location)
    await #expect(throws: AccrueScenarioSeedingError.otherScenario(seeded: "everything-default", requested: "money-history")) {
      try await AccrueScenarioSeeding(.moneyHistory).seed(reopened, at: location)
    }
    try await AccrueScenarioSeeding(.everythingDefault).seed(reopened, at: location)
  }

  @Test("should seed the scenario before the vault is ready, on the scenario's day, as the owner's vault")
  func shouldSeedTheScenarioBeforeTheVaultIsReady() async throws {
    let (_, opened) = try await opened(try mode(scenario: AccrueUITestScenario.everythingDefault.rawValue))

    #expect(try await AccrueUITestScenario.isSeeded(opened.store))
    #expect(try await AccrueScreenContext(opened).today().date == Self.june15)
    #expect(!opened.isDemo)
  }

  @Test("should seed nothing for the fresh scenario, so onboarding shows")
  func shouldSeedNothingForTheFreshScenario() async throws {
    let (_, opened) = try await opened(try mode(scenario: AccrueUITestScenario.fresh.rawValue))

    #expect(try await !AccrueUITestScenario.isSeeded(opened.store))
  }

  @Test("should not seed a vault deleted and opened again in the same process")
  func shouldNotSeedAVaultOpenedAgain() async throws {
    let (vault, first) = try await opened(try mode(scenario: AccrueUITestScenario.everythingDefault.rawValue))
    await vault.reopen {}
    let second = try #require(vault.opened)

    #expect(first.store !== second.store)
    #expect(try await !AccrueUITestScenario.isSeeded(second.store))
  }

  @Test("should not seed a disk vault again on a relaunch of the same run, even once its store was deleted")
  func shouldSeedADiskVaultOncePerRun() async throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let (_, first) = try await opened(try mode(scenario: AccrueUITestScenario.everythingDefault.rawValue, directory: directory))
    #expect(try await AccrueUITestScenario.isSeeded(first.store))
    let vault = try AccrueVault(directory: directory)
    try first.store.close()
    try FileManager.default.removeItem(at: vault.databaseURL.deletingLastPathComponent())

    let (_, relaunched) = try await opened(try mode(scenario: AccrueUITestScenario.everythingDefault.rawValue, directory: directory))

    #expect(FileManager.default.fileExists(atPath: vault.databaseURL.path(percentEncoded: false)))
    #expect(try await !AccrueUITestScenario.isSeeded(relaunched.store))
  }

  @Test("should close the period-due scenario's ended month on the first foreground, as for the owner's vault")
  func shouldCloseThePeriodDueScenarioOnTheFirstForeground() async throws {
    let (_, opened) = try await opened(try mode(scenario: AccrueUITestScenario.periodDue.rawValue))
    let moment = EditMoment(instantMillis: AccrueClock.millis(opened.clock.now()), today: try await AccrueScreenContext(opened).today().date)
    let closable = { try await opened.store.read { transaction in try BudgetCloseReads.closable(in: transaction, at: moment) } }
    #expect(try await !closable().isEmpty)
    let closer = BudgetPeriodCloser()
    defer { closer.follow(nil) }

    closer.follow(opened)
    await closer.phaseChanged(isActive: true)?.value

    #expect(try await closable().isEmpty)
  }
}
