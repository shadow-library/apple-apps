#if DEBUG
  import Foundation
  import MemoirCore
  import ShadowAI
  import ShadowAppShell
  import ShadowCore
  import SwiftUI
  import Synchronization

  /// Debug builds only: a UI-test launch (`UITestMode`) as Memoir's seams take it. The clock and the zone are the launch's, or its scenario's when the
  /// launch fixes none; the vault opens in the run's directory or in memory and is seeded once; device choices go to the `.uitest` suite; AI is a
  /// scripted route of the owner's, not the demo; rates are never fetched, Health is never read and reminders are never scheduled. Every other gate
  /// takes the vault for the owner's, so budget closes run and Settings shows what the owner sees.
  nonisolated struct MemoirUITestMode: Sendable {
    /// Read at launch, so a launch naming a scenario Memoir does not have stops there.
    @TaskLocal static var current: MemoirUITestMode? = launched(UITestMode.current)

    static let scenarioFlag = UITestLaunchOptions.flag + "Scenario"

    let options: UITestLaunchOptions
    let scenario: MemoirUITestScenario?
    /// Nil when the launch fixes no instant and names no scenario: the vault keeps the trusted wall clock.
    let clock: UITestClock?
    /// Nil when neither the launch nor its scenario names a zone: the device's governs.
    let timeZone: TimeZone?
    let defaults: @Sendable () -> UserDefaults
    let vaultDirectory: @Sendable () throws(VaultOpenError) -> URL?

    init(
      options: UITestLaunchOptions, defaults: @escaping @Sendable () -> UserDefaults,
      vaultDirectory: @escaping @Sendable () throws(VaultOpenError) -> URL?, launchedAt: ContinuousClock.Instant = .now
    ) throws(UITestLaunchError) {
      let scenario = try options.scenario.map { name throws(UITestLaunchError) in try Self.scenario(named: name) }
      self.options = options
      self.scenario = scenario
      clock = Self.clock(options.clock, scenario: scenario, launchedAt: launchedAt)
      timeZone = options.timeZone ?? scenario?.timeZone
      self.defaults = defaults
      self.vaultDirectory = vaultDirectory
    }

    init(_ mode: UITestMode) throws(UITestLaunchError) {
      try self.init(
        options: mode.options, defaults: { mode.defaults(for: .memoir) },
        vaultDirectory: { () throws(VaultOpenError) in try mode.vaultDirectory(for: .memoir) })
    }

    static func scenario(named name: String) throws(UITestLaunchError) -> MemoirUITestScenario {
      guard let scenario = MemoirUITestScenario(rawValue: name) else { throw .invalidValue(flag: scenarioFlag, value: name) }
      return scenario
    }

    static func clock(_ clock: UITestLaunchOptions.Clock, scenario: MemoirUITestScenario?, launchedAt: ContinuousClock.Instant) -> UITestClock? {
      switch clock {
      case .fixed: return UITestClock(clock, launchedAt: launchedAt)
      case .system:
        guard let scenario else { return nil }
        return UITestClock(.fixed(scenario.anchor, scenario.clock.launchMode), launchedAt: launchedAt)
      }
    }

    static func launched(_ mode: UITestMode?) -> MemoirUITestMode? {
      guard let mode else { return nil }
      do {
        return try MemoirUITestMode(mode)
      } catch {
        fatalError("UI-test launch refused (\(error.code)): \(error.errorDescription ?? "")")
      }
    }

    @MainActor
    static func applyLaunchSettings() {
      guard current != nil, let mode = UITestMode.current else { return }
      mode.applyLaunchSettings()
    }
  }

  nonisolated extension MemoirUITestClock {
    var launchMode: UITestLaunchOptions.ClockMode {
      switch self {
      case .frozen: .frozen
      case .running: .running
      }
    }
  }

  nonisolated enum MemoirScenarioSeedingError: ShadowError, Equatable {
    case otherScenario(seeded: String, requested: String)
    case seedFailed(String)
    case markerUnavailable(String)

    var code: String {
      switch self {
      case .otherScenario: "memoir_uitest.other_scenario"
      case .seedFailed: "memoir_uitest.seed_failed"
      case .markerUnavailable: "memoir_uitest.marker_unavailable"
      }
    }

    var errorDescription: String? {
      switch self {
      case .otherScenario(let seeded, let requested):
        "This run's vault holds the scenario \(seeded), so it cannot open as \(requested); give each scenario its own run id."
      case .seedFailed(let reason), .markerUnavailable(let reason): reason
      }
    }
  }

  /// Seeds a launch's scenario into the vault it opens once per process, and on disk once per run, so a vault deleted and opened again stays empty as
  /// the owner's would. A seed that failed is tried again by the next open.
  nonisolated final class MemoirScenarioSeeding: Sendable {
    static let markerName = ".memoir-scenario-seeded"

    let scenario: MemoirUITestScenario
    private let seeded = Mutex(false)

    init(_ scenario: MemoirUITestScenario) {
      self.scenario = scenario
    }

    func seed(_ opened: MemoirOpenedVault, at location: MemoirVaultLocation) async throws(MemoirScenarioSeedingError) {
      if seeded.withLock({ $0 }) { return }
      let marker = Self.marker(at: location)
      if let marker, let recorded = try Self.recorded(at: marker) {
        guard recorded == scenario.rawValue else { throw .otherScenario(seeded: recorded, requested: scenario.rawValue) }
        return
      }
      do {
        try await scenario.seed(opened.stores)
        try await opened.refreshDay()
      } catch {
        throw .seedFailed(error.localizedDescription)
      }
      if let marker {
        do {
          try Data(scenario.rawValue.utf8).write(to: marker, options: .atomic)
        } catch {
          throw .markerUnavailable(error.localizedDescription)
        }
      }
      seeded.withLock { $0 = true }
    }

    static func marker(at location: MemoirVaultLocation) -> URL? {
      guard case .vault(let vault) = location else { return nil }
      return vault.directory.appending(path: markerName, directoryHint: .notDirectory)
    }

    private static func recorded(at marker: URL) throws(MemoirScenarioSeedingError) -> String? {
      guard FileManager.default.fileExists(atPath: marker.path(percentEncoded: false)) else { return nil }
      do {
        return try String(contentsOf: marker, encoding: .utf8)
      } catch {
        throw .markerUnavailable(error.localizedDescription)
      }
    }
  }

  extension VaultModel where Opened == MemoirOpenedVault {
    static func live(in mode: MemoirUITestMode?) -> MemoirVaultModel {
      let seeding = mode?.scenario.map(MemoirScenarioSeeding.init)
      return MemoirVaultModel { wallClock throws(VaultOpenError) in
        do throws(MemoirVaultOpenError) {
          let location = try MemoirVaultOpener.appLocation(in: mode)
          let opened = try await MemoirVaultOpener.open(
            location, appVersion: try MemoirVaultOpener.buildVersion(), clock: .launch(wallClock: wallClock, in: mode))
          do throws(MemoirScenarioSeedingError) {
            try await seeding?.seed(opened, at: location)
          } catch {
            throw .openFailed("\(error.code): \(error.errorDescription ?? "")")
          }
          return opened
        } catch {
          throw error.vaultOpenError
        }
      }
    }
  }

  nonisolated extension MemoirVaultOpener {
    /// The run's directory or memory under a UI test, never the owner's vault; the owner's location otherwise.
    static func appLocation(in mode: MemoirUITestMode?) throws(MemoirVaultOpenError) -> MemoirVaultLocation {
      guard let mode else { return try ownerLocation() }
      let directory: URL?
      do {
        directory = try mode.vaultDirectory()
      } catch {
        throw .locationUnavailable(error.localizedDescription)
      }
      guard let directory else { return .inMemory }
      do {
        return .vault(try MemoirVault(directory: directory))
      } catch {
        throw .locationUnavailable(error.localizedDescription)
      }
    }
  }

  nonisolated extension MemoirClock {
    static func launch(
      wallClock: @escaping @Sendable () -> Date, deviceZone: @escaping @Sendable () -> TimeZone = { TimeZone.current }, in mode: MemoirUITestMode?
    ) -> MemoirClock {
      guard let mode else { return MemoirClock(now: wallClock, deviceZone: deviceZone) }
      let now = mode.clock.map { clock in { @Sendable in clock.now() } } ?? wallClock
      return MemoirClock(now: now, deviceZone: mode.timeZone.map { zone in { @Sendable in zone } } ?? deviceZone)
    }
  }

  nonisolated extension MemoirDeviceDefaults {
    static func suite(in mode: MemoirUITestMode?) -> UserDefaults {
      mode?.defaults() ?? AppDefaults.suite(for: .memoir)
    }
  }

  nonisolated extension MemoirTemporaryFolder {
    static func name(_ purpose: String, in mode: MemoirUITestMode?) -> String {
      mode == nil ? owner(purpose) : "\(AppIdentity.memoir.id)\(UITestMode.defaultsSuffix).\(purpose)"
    }
  }

  extension DemoScript {
    nonisolated static let memoirUITest = DemoScript(
      rules: MemoirDemo.insightRules(
        limitationNote: "The answer is scripted, so it supports only rough patterns.", quest: MemoirUITestScenario.everythingDefault.recordID(.quest, "walk"))
        + [.memoirReceipt],
      fallback: "This answer comes from a script on this device rather than from a model.")
  }

  extension AIServices {
    /// The owner's Anthropic route answered by a script under a UI test, so no flow needs a key, nothing is sent and no screen says it is the demo.
    static func memoirApp(in mode: MemoirUITestMode?, defaults: UserDefaults? = nil) -> AIServices {
      guard let mode else { return memoir(defaults: defaults) }
      return scripted(identity: .memoir, script: .memoirUITest, disclosures: ConsentDisclosure.memoir, requestGuard: { _ in nil }, defaults: defaults ?? mode.defaults())
    }
  }

  extension MemoirRates {
    /// A UI test's rates come from its scenario; it fetches none.
    nonisolated static func liveClient(in mode: MemoirUITestMode?) -> any RatesClient {
      mode == nil ? FrankfurterRatesClient() : UITestRatesClient()
    }
  }

  nonisolated struct UITestRatesClient: RatesClient {
    func rates(for pairs: Set<CurrencyPair>, on date: LocalDate) async throws(RatesClientError) -> [CurrencyPair: DecimalText] {
      throw .unavailable("a UI test fetches no exchange rates")
    }
  }

  extension ReminderScheduler {
    static func liveNotifications(in mode: MemoirUITestMode?) -> any ReminderNotifications {
      mode == nil ? ownerNotifications() : InertReminderNotifications()
    }
  }

  extension HealthEnvironment {
    /// Reads nothing, whatever the build is signed with, so no run imports the simulator's or the device's Health.
    @MainActor
    static func live(in mode: MemoirUITestMode?) -> HealthEnvironment {
      guard mode != nil else { return device() }
      #if os(iOS)
        return HealthEnvironment(availability: .notEntitled, device: nil, source: nil, preferences: HealthPreferences())
      #else
        return HealthEnvironment(availability: .otherPlatform, device: nil, source: nil, preferences: HealthPreferences())
      #endif
    }
  }

  extension View {
    /// Names the opening screen while a UI-test launch seeds its scenario, so a flow can wait for the seed to end.
    @ViewBuilder
    func uiTestSeedingPlaceholder() -> some View {
      if MemoirUITestMode.current?.scenario != nil {
        accessibilityIdentifier(UITestAccessibilityID.seedingPlaceholder)
      } else {
        self
      }
    }
  }
#endif
