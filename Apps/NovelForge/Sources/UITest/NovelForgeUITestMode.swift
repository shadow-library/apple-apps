#if DEBUG
  import Foundation
  import NovelForgeCore
  import ShadowAppShell
  import ShadowCore
  import ShadowStore

  /// Debug builds only: a UI-test launch (`UITestMode`) as Novel Forge's seams take it. The library opens in the run's directory or in memory, never the
  /// owner's, and is seeded with the launch's scenario; device choices go to the `.uitest` suite through `AppDefaults`; AI is the live services the shell
  /// builds for a UI test (keys in memory, nothing sent), so every AI action meets the provider sheet, and a flow that needs answers enters the demo.
  /// Novel Forge keeps the wall clock and the device's zone, so a launch that fixes an instant or names a zone stops here.
  nonisolated struct NovelForgeUITestMode: Sendable {
    /// Read at launch, so a launch naming a scenario Novel Forge does not have stops there.
    static let current: NovelForgeUITestMode? = launched(UITestMode.current)

    static let scenarioFlag = UITestLaunchOptions.flag + "Scenario"
    static let nowFlag = UITestLaunchOptions.flag + "Now"
    static let timeZoneFlag = UITestLaunchOptions.flag + "TimeZone"
    static let markerName = ".novelforge-scenario"

    let options: UITestLaunchOptions
    let scenario: NovelForgeUITestScenario?
    let vaultDirectory: @Sendable () throws(VaultOpenError) -> URL?

    init(options: UITestLaunchOptions, vaultDirectory: @escaping @Sendable () throws(VaultOpenError) -> URL?) throws(UITestLaunchError) {
      if case .fixed(let now, _) = options.clock { throw .invalidValue(flag: Self.nowFlag, value: now.formatted(.iso8601)) }
      if let timeZone = options.timeZone { throw .invalidValue(flag: Self.timeZoneFlag, value: timeZone.identifier) }
      scenario = try options.scenario.map { name throws(UITestLaunchError) in try Self.scenario(named: name) }
      self.options = options
      self.vaultDirectory = vaultDirectory
    }

    init(_ mode: UITestMode) throws(UITestLaunchError) {
      try self.init(options: mode.options) { () throws(VaultOpenError) in try mode.vaultDirectory(for: .novelForge) }
    }

    /// A seeded scenario stands for a device past its first run, so only a fresh library shows the welcome.
    static var answersWelcome: Bool {
      guard let scenario = current?.scenario else { return false }
      return scenario != .fresh
    }

    static func scenario(named name: String) throws(UITestLaunchError) -> NovelForgeUITestScenario {
      guard let scenario = NovelForgeUITestScenario(rawValue: name) else { throw .invalidValue(flag: scenarioFlag, value: name) }
      return scenario
    }

    static func launched(_ mode: UITestMode?) -> NovelForgeUITestMode? {
      guard let mode else { return nil }
      do {
        return try NovelForgeUITestMode(mode)
      } catch {
        fatalError("UI-test launch refused (\(error.code)): \(error.errorDescription ?? "")")
      }
    }

    @MainActor
    static func applyLaunchSettings() {
      guard current != nil, let mode = UITestMode.current else { return }
      mode.applyLaunchSettings()
    }

    /// The run's directory for a disk vault, memory otherwise.
    func location() throws(VaultOpenError) -> StoreLocation {
      guard let directory = try vaultDirectory() else { return .inMemory }
      return .file(directory.appending(path: "vault.sqlite"))
    }

    /// Seeds the scenario into the library just opened. A disk vault records its scenario beside it, so a relaunch keeps what the flow did and a launch
    /// naming another scenario for the same vault stops rather than mixing the two.
    func seed(_ store: VaultStore, at location: StoreLocation) async throws(VaultOpenError) {
      guard let scenario else { return }
      let marker = Self.marker(at: location)
      if let marker, let recorded = try Self.recorded(at: marker) {
        guard recorded == scenario.rawValue else {
          throw .openFailed("This run's vault holds the scenario \(recorded), so it cannot open as \(scenario.rawValue); give each scenario its own vault key.")
        }
        return
      }
      do {
        try await scenario.seed(store)
      } catch {
        throw .openFailed("\(error.code): \(error.errorDescription ?? "")")
      }
      guard let marker else { return }
      do {
        try Data(scenario.rawValue.utf8).write(to: marker, options: .atomic)
      } catch {
        throw .locationUnavailable(error.localizedDescription)
      }
    }

    static func marker(at location: StoreLocation) -> URL? {
      guard case .file(let database) = location else { return nil }
      return database.deletingLastPathComponent().appending(path: markerName, directoryHint: .notDirectory)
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
