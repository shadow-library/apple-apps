#if DEBUG
  import Foundation
  import AccrueCore
  import ShadowAI
  import ShadowAppShell
  import ShadowCore
  import SwiftUI
  import Synchronization

  /// Debug builds only: a UI-test launch (`UITestMode`) as Shadow Accrue's seams take it. The clock and the zone are the launch's, or its scenario's when the
  /// launch fixes none; the vault opens in the run's directory or in memory and is seeded once; device choices go to the `.uitest` suite; AI is a
  /// scripted route of the owner's, not the demo; rates are never fetched and reminders are never scheduled. Every other gate
  /// takes the vault for the owner's, so budget closes run and Settings shows what the owner sees.
  nonisolated struct AccrueUITestMode: Sendable {
    /// Read at launch, so a launch naming a scenario Shadow Accrue does not have stops there.
    @TaskLocal static var current: AccrueUITestMode? = launched(UITestMode.current)

    static let scenarioFlag = UITestLaunchOptions.flag + "Scenario"

    let options: UITestLaunchOptions
    let scenario: AccrueUITestScenario?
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
        options: mode.options, defaults: { mode.defaults(for: .accrue) },
        vaultDirectory: { () throws(VaultOpenError) in try mode.vaultDirectory(for: .accrue) })
    }

    static func scenario(named name: String) throws(UITestLaunchError) -> AccrueUITestScenario {
      guard let scenario = AccrueUITestScenario(rawValue: name) else { throw .invalidValue(flag: scenarioFlag, value: name) }
      return scenario
    }

    static func clock(_ clock: UITestLaunchOptions.Clock, scenario: AccrueUITestScenario?, launchedAt: ContinuousClock.Instant) -> UITestClock? {
      switch clock {
      case .fixed: return UITestClock(clock, launchedAt: launchedAt)
      case .system:
        guard let scenario else { return nil }
        return UITestClock(.fixed(scenario.anchor, scenario.clock.launchMode), launchedAt: launchedAt)
      }
    }

    static func launched(_ mode: UITestMode?) -> AccrueUITestMode? {
      guard let mode else { return nil }
      do {
        return try AccrueUITestMode(mode)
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

  nonisolated extension AccrueUITestClock {
    var launchMode: UITestLaunchOptions.ClockMode {
      switch self {
      case .frozen: .frozen
      case .running: .running
      }
    }
  }

  nonisolated enum AccrueScenarioSeedingError: ShadowError, Equatable {
    case otherScenario(seeded: String, requested: String)
    case seedFailed(String)
    case markerUnavailable(String)

    var code: String {
      switch self {
      case .otherScenario: "accrue_uitest.other_scenario"
      case .seedFailed: "accrue_uitest.seed_failed"
      case .markerUnavailable: "accrue_uitest.marker_unavailable"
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
  nonisolated final class AccrueScenarioSeeding: Sendable {
    static let markerName = ".accrue-scenario-seeded"

    let scenario: AccrueUITestScenario
    private let seeded = Mutex(false)

    init(_ scenario: AccrueUITestScenario) {
      self.scenario = scenario
    }

    func seed(_ opened: AccrueOpenedVault, at location: AccrueVaultLocation) async throws(AccrueScenarioSeedingError) {
      if seeded.withLock({ $0 }) { return }
      let marker = Self.marker(at: location)
      if let marker, let recorded = try Self.recorded(at: marker) {
        guard recorded == scenario.rawValue else { throw .otherScenario(seeded: recorded, requested: scenario.rawValue) }
        return
      }
      do {
        try await scenario.seed(opened.store)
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

    static func marker(at location: AccrueVaultLocation) -> URL? {
      guard case .vault(let vault) = location else { return nil }
      return vault.directory.appending(path: markerName, directoryHint: .notDirectory)
    }

    private static func recorded(at marker: URL) throws(AccrueScenarioSeedingError) -> String? {
      guard FileManager.default.fileExists(atPath: marker.path(percentEncoded: false)) else { return nil }
      do {
        return try String(contentsOf: marker, encoding: .utf8)
      } catch {
        throw .markerUnavailable(error.localizedDescription)
      }
    }
  }

  extension VaultModel where Opened == AccrueOpenedVault {
    static func live(in mode: AccrueUITestMode?) -> AccrueVaultModel {
      let seeding = mode?.scenario.map(AccrueScenarioSeeding.init)
      return AccrueVaultModel { wallClock throws(VaultOpenError) in
        do throws(AccrueVaultOpenError) {
          let location = try AccrueVaultOpener.appLocation(in: mode)
          let opened = try await AccrueVaultOpener.open(location, clock: .launch(wallClock: wallClock, in: mode))
          do throws(AccrueScenarioSeedingError) {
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

  nonisolated extension AccrueVaultOpener {
    /// The run's directory or memory under a UI test, never the owner's vault; the owner's location otherwise.
    static func appLocation(in mode: AccrueUITestMode?) throws(AccrueVaultOpenError) -> AccrueVaultLocation {
      guard let mode else { return try ownerLocation() }
      let directory: URL?
      do {
        directory = try mode.vaultDirectory()
      } catch {
        throw .locationUnavailable(error.localizedDescription)
      }
      guard let directory else { return .inMemory }
      do {
        return .vault(try AccrueVault(directory: directory))
      } catch {
        throw .locationUnavailable(error.localizedDescription)
      }
    }
  }

  nonisolated extension AccrueClock {
    static func launch(
      wallClock: @escaping @Sendable () -> Date, deviceZone: @escaping @Sendable () -> TimeZone = { TimeZone.current }, in mode: AccrueUITestMode?
    ) -> AccrueClock {
      guard let mode else { return AccrueClock(now: wallClock, deviceZone: deviceZone) }
      let now = mode.clock.map { clock in { @Sendable in clock.now() } } ?? wallClock
      return AccrueClock(now: now, deviceZone: mode.timeZone.map { zone in { @Sendable in zone } } ?? deviceZone)
    }
  }

  nonisolated extension AccrueDeviceDefaults {
    static func suite(in mode: AccrueUITestMode?) -> UserDefaults {
      mode?.defaults() ?? AppDefaults.suite(for: .accrue)
    }
  }

  nonisolated extension AccrueTemporaryFolder {
    static func name(_ purpose: String, in mode: AccrueUITestMode?) -> String {
      mode == nil ? owner(purpose) : "\(AppIdentity.accrue.id)\(UITestMode.defaultsSuffix).\(purpose)"
    }
  }

  extension DemoScript {
    nonisolated static let accrueUITest = DemoScript(
      rules: AccrueDemo.insightRules(limitationNote: "The answer is scripted, so it supports only rough patterns.") + [.accrueReceipt],
      fallback: "This answer comes from a script on this device rather than from a model.")
  }

  extension AIServices {
    /// The owner's Anthropic route answered by a script under a UI test, so no flow needs a key, nothing is sent and no screen says it is the demo.
    static func accrueApp(in mode: AccrueUITestMode?, defaults: UserDefaults? = nil) -> AIServices {
      guard let mode else { return accrue(defaults: defaults) }
      return scripted(identity: .accrue, script: .accrueUITest, disclosures: ConsentDisclosure.accrue, requestGuard: { _ in nil }, defaults: defaults ?? mode.defaults())
    }
  }

  extension AccrueRates {
    /// A UI test's rates come from its scenario; it fetches none.
    nonisolated static func liveClient(in mode: AccrueUITestMode?) -> any RatesClient {
      mode == nil ? FrankfurterRatesClient() : UITestRatesClient()
    }
  }

  nonisolated struct UITestRatesClient: RatesClient {
    func rates(for pairs: Set<CurrencyPair>, on date: LocalDate) async throws(RatesClientError) -> [CurrencyPair: DecimalText] {
      throw .unavailable("a UI test fetches no exchange rates")
    }
  }

  extension ReminderScheduler {
    static func liveNotifications(in mode: AccrueUITestMode?) -> any ReminderNotifications {
      mode == nil ? ownerNotifications() : InertReminderNotifications()
    }
  }

  extension View {
    /// Names the opening screen while a UI-test launch seeds its scenario, so a flow can wait for the seed to end.
    @ViewBuilder
    func uiTestSeedingPlaceholder() -> some View {
      if AccrueUITestMode.current?.scenario != nil {
        accessibilityIdentifier(UITestAccessibilityID.seedingPlaceholder)
      } else {
        self
      }
    }
  }
#endif
