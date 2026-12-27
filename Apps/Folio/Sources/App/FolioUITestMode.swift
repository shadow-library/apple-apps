#if DEBUG
  import FolioCore
  import Foundation
  import ShadowAppShell
  import ShadowCore

  extension FolioUITestScenario {
    /// Every scenario but the first starts after the storage question; UI tests never sync, so the answer is this device.
    var presetAnswer: OnboardingAnswer? { self == .onboarding ? nil : .local }
  }

  /// Debug builds only: a UI-test launch (`UITestMode`) mapped onto Shadow Folio. The workspace opens in the run's directory or, for a memory vault, in the app's
  /// temporary folder, never the owner's, and is seeded with FolioCore's scenario. Shadow Folio has no demo, so `-ShadowDemo` stops the launch.
  nonisolated struct FolioUITestMode: Sendable {
    static let current: FolioUITestMode? = launched(UITestMode.current)

    static let scenarioFlag = UITestLaunchOptions.flag + "Scenario"
    static let markerName = ".folio-scenario"

    let scenario: FolioUITestScenario
    /// Nil when the launch fixes no instant: the workspace keeps the trusted wall clock.
    let clock: UITestClock?
    /// Nil when the launch names no zone: the device's governs.
    let timeZone: TimeZone?
    let vaultDirectory: @Sendable () throws(VaultOpenError) -> URL?

    init(
      options: UITestLaunchOptions, isDemoRequested: Bool, vaultDirectory: @escaping @Sendable () throws(VaultOpenError) -> URL?, launchedAt: ContinuousClock.Instant = .now
    ) throws(UITestLaunchError) {
      if isDemoRequested { throw .invalidValue(flag: DemoDirectory.launchArgument, value: UITestLaunchOptions.flagValue) }
      scenario = try options.scenario.map { name throws(UITestLaunchError) in try Self.scenario(named: name) } ?? .empty
      clock = if case .fixed = options.clock { UITestClock(options.clock, launchedAt: launchedAt) } else { nil }
      timeZone = options.timeZone
      self.vaultDirectory = vaultDirectory
    }

    static func scenario(named name: String) throws(UITestLaunchError) -> FolioUITestScenario {
      guard let scenario = FolioUITestScenario(rawValue: name) else { throw .invalidValue(flag: scenarioFlag, value: name) }
      return scenario
    }

    static func launched(_ mode: UITestMode?) -> FolioUITestMode? {
      guard let mode else { return nil }
      do {
        return try FolioUITestMode(options: mode.options, isDemoRequested: DemoDirectory.isRequested()) { () throws(VaultOpenError) in try mode.vaultDirectory(for: .folio) }
      } catch {
        fatalError("UI-test launch refused (\(error.code)): \(error.errorDescription ?? "")")
      }
    }

    /// Runs in `App.init`, before any view reads whether onboarding was answered.
    @MainActor
    static func validateScenario() {
      guard let current else { return }
      preset(current.scenario, in: AppDefaults.suite(for: .folio))
    }

    /// A relaunch keeps what the flow chose.
    @MainActor
    static func preset(_ scenario: FolioUITestScenario, in defaults: UserDefaults) {
      guard let answer = scenario.presetAnswer, defaults.string(forKey: OnboardingAnswer.key) == nil else { return }
      defaults.set(answer.rawValue, forKey: OnboardingAnswer.key)
    }

    func open(wallClock: @escaping @Sendable () -> Date) async throws(VaultOpenError) -> FolioWorkspace {
      let directory = try vaultDirectory()
      let location = try directory.map { url throws(VaultOpenError) in FolioVaultLocation.vault(try Self.vault(in: url)) } ?? .temporary
      let now = clock.map { clock in { @Sendable in clock.now() } } ?? wallClock
      let zone = timeZone.map { zone in { @Sendable in zone } } ?? { @Sendable in .current }
      let workspace = try await FolioVaultOpener.open(location, wallClock: now, zone: zone)
      try await seed(workspace, marker: directory?.appending(path: Self.markerName, directoryHint: .notDirectory))
      return workspace
    }

    /// The run's directory is named after the flow, whose dots no vault's name may have.
    static func vault(in directory: URL) throws(VaultOpenError) -> FolioVault {
      try FolioVaultOpener.vault(at: directory.appending(path: VaultDirectory.defaultName, directoryHint: .isDirectory))
    }

    /// A disk vault records its scenario beside it, so a relaunch keeps what the flow did, and a launch naming another scenario for the same vault stops rather
    /// than mixing the two.
    private func seed(_ workspace: FolioWorkspace, marker: URL?) async throws(VaultOpenError) {
      if let marker, let recorded = try Self.recorded(at: marker) {
        guard recorded == scenario.rawValue else {
          throw .openFailed("This run's workspace holds the scenario \(recorded), so it cannot open as \(scenario.rawValue); give each scenario its own vault key.")
        }
        return
      }
      do {
        try await FolioUITestSeed(workspace).seed(scenario)
      } catch {
        throw .openFailed("The \(scenario.rawValue) scenario could not be seeded (\(error.code)).")
      }
      guard let marker else { return }
      do {
        try Data(scenario.rawValue.utf8).write(to: marker, options: .atomic)
      } catch {
        throw .locationUnavailable(error.localizedDescription)
      }
    }

    private static func recorded(at marker: URL) throws(VaultOpenError) -> String? {
      guard FileManager.default.fileExists(atPath: marker.path(percentEncoded: false)) else { return nil }
      do {
        return try String(contentsOf: marker, encoding: .utf8)
      } catch {
        throw .locationUnavailable(error.localizedDescription)
      }
    }
  }
#endif
