#if DEBUG
  import Foundation
  import ShadowCore
  import ShadowKeychain
  import ShadowSyncRuntime
  import Synchronization

  /// Debug builds only: the process was launched by a UI test (`-ShadowUITest`, `UITestLaunchOptions`). The shell then keeps the owner's data out of reach:
  /// defaults go to the app's `.uitest` suites, every keychain store is in memory, live AI sends nothing, sync stays inert, and a disk vault lives in the
  /// app's temporary directory. The suites and the disk vault are wiped on the run's first launch: every launch for a memory vault, a launch whose run id
  /// or vault key differs from the recorded one for a disk vault.
  public nonisolated final class UITestMode: Sendable {
    /// Any `-ShadowUITest*` argument asks for UI-test mode, so a launch whose options do not parse stops here rather than running against the owner's data;
    /// so does one in the owner's bundle, the `.uitest` bundle run any other way, and the owner's app hosting tests (`UITestProcess.validate`).
    public static let current: UITestMode? = launched(.current)

    public static let defaultsSuffix = ".uitest"

    /// Call first in the app's `init`, which runs before SwiftUI makes its delegate, so a refused process (`UITestProcess.validate`) stops before any
    /// launch work, the cleanup of the owner's leftovers included.
    public static func validateLaunch() {
      _ = current
    }
    /// A dot keeps it outside the run-id alphabet, so no run directory can take its name.
    static let runMarkerName = ".run-id"
    private static let demoSuffix = ".demo"

    public let options: UITestLaunchOptions
    public let clock: UITestClock
    let keychain = UITestKeychain()
    private let temporaryDirectory: URL
    private let bundleIdentifier: String?
    private let prepared = Mutex<Set<String>>([])

    init?(
      arguments: [String], bundleIdentifier: String? = nil, temporaryDirectory: URL = FileManager.default.temporaryDirectory,
      launchedAt: ContinuousClock.Instant = .now
    ) throws(UITestLaunchError) {
      guard Self.isRequested(by: arguments) else { return nil }
      options = try UITestLaunchOptions(arguments: arguments)
      clock = UITestClock(options.clock, launchedAt: launchedAt)
      self.bundleIdentifier = bundleIdentifier
      self.temporaryDirectory = temporaryDirectory
    }

    static func isRequested(by arguments: [String]) -> Bool {
      arguments.contains { $0.hasPrefix(UITestLaunchOptions.flag) }
    }

    static func launched(_ process: UITestProcess) -> UITestMode? {
      do {
        return try launch(process)
      } catch {
        fatalError(failureMessage(error))
      }
    }

    static func launch(_ process: UITestProcess, temporaryDirectory: URL = FileManager.default.temporaryDirectory) throws(UITestLaunchError) -> UITestMode? {
      try process.validate()
      return try UITestMode(arguments: process.arguments, bundleIdentifier: process.bundleIdentifier, temporaryDirectory: temporaryDirectory)
    }

    static func failureMessage(_ error: some ShadowError) -> String {
      "UI-test launch refused (\(error.code)): \(error.errorDescription ?? "")"
    }

    /// Novel Forge runs `AIServices.demo` in UI-test mode and Memoir `AIServices.scripted`; `AIServices.live` still builds, with in-memory keys and a transport that sends nothing.
    public var requiresOfflineAI: Bool { true }

    public var timeZone: TimeZone? { options.timeZone }

    public func defaultsSuiteName(for identity: AppIdentity) -> String { identity.id + Self.defaultsSuffix }

    /// Prepares the run too, so a demo entered before anything else read the defaults is not wiped under it.
    public func demoDefaultsSuiteName(for identity: AppIdentity) -> String {
      prepare(identity)
      return defaultsSuiteName(for: identity) + Self.demoSuffix
    }

    /// In the app's `.uitest` bundle the suite is the process's own domain, which `UserDefaults(suiteName:)` refuses to open (it returns nil).
    public func defaults(for identity: AppIdentity) -> UserDefaults {
      prepare(identity)
      let name = defaultsSuiteName(for: identity)
      if name == bundleIdentifier { return .standard }
      guard let suite = UserDefaults(suiteName: name) else { fatalError("The UI-test defaults suite \(name) cannot be opened.") }
      return suite
    }

    /// Nil for a memory vault; for a disk vault, `<temporary directory>/<app id>.uitest/<run id>/`, or `…/<run id>/<vault key>/` for a keyed one, which
    /// outlives relaunches with the same run id and key.
    public func vaultDirectory(for identity: AppIdentity) throws(VaultOpenError) -> URL? {
      guard options.vault == .disk, let runID = options.runID else { return nil }
      prepare(identity)
      let directory = diskVaultDirectory(for: identity, runID: runID)
      guard FileManager.default.fileExists(atPath: directory.path(percentEncoded: false)) else {
        throw .locationUnavailable("The UI-test vault directory could not be made in the temporary directory.")
      }
      return directory
    }

    func root(for identity: AppIdentity) -> URL {
      temporaryDirectory.appending(path: defaultsSuiteName(for: identity), directoryHint: .isDirectory)
    }

    func secureStore(service: String) -> any SecureStore {
      keychain.store(service: service)
    }

    func syncSecureStores(app: String) -> SyncSecureStores {
      SyncSecureStores(
        ring: keychain.store(service: "\(app).sync"), credentials: keychain.store(service: "\(app).sync.credentials"),
        marker: keychain.store(service: "\(app).sync.device"), tokens: keychain.store(service: "\(app).sync.tokens"))
    }

    func requireInertSync() throws(UITestModeError) {
      guard options.sync == .inert else { throw .cloudKitSyncUnavailable }
    }

    private func diskVaultDirectory(for identity: AppIdentity, runID: String) -> URL {
      let run = root(for: identity).appending(path: runID, directoryHint: .isDirectory)
      guard let vaultKey = options.vaultKey else { return run }
      return run.appending(path: vaultKey, directoryHint: .isDirectory)
    }

    /// Neither a run id nor a key holds a slash, so each marker names one vault.
    private func diskMarker(runID: String) -> String {
      options.vaultKey.map { "\(runID)/\($0)" } ?? runID
    }

    private func prepare(_ identity: AppIdentity) {
      prepared.withLock { prepared in
        guard prepared.insert(identity.id).inserted else { return }
        guard options.vault == .disk, let runID = options.runID else { return clearSuites(of: identity) }
        prepareDisk(identity, runID: runID)
      }
    }

    /// The marker is written last, so a launch that stopped part way wipes again next time. A new key wipes the vault the run's previous key left, so flows
    /// run one after another each start from nothing.
    private func prepareDisk(_ identity: AppIdentity, runID: String) {
      let root = root(for: identity)
      let marker = root.appending(path: Self.runMarkerName)
      let recorded = diskMarker(runID: runID)
      guard (try? String(contentsOf: marker, encoding: .utf8)) != recorded else { return }
      let files = FileManager.default
      if files.fileExists(atPath: root.path(percentEncoded: false)) { try? files.removeItem(at: root) }
      clearSuites(of: identity)
      guard (try? files.createDirectory(at: diskVaultDirectory(for: identity, runID: runID), withIntermediateDirectories: true)) != nil else { return }
      try? Data(recorded.utf8).write(to: marker, options: .atomic)
    }

    private func clearSuites(of identity: AppIdentity) {
      for name in [defaultsSuiteName(for: identity), defaultsSuiteName(for: identity) + Self.demoSuffix] {
        UserDefaults.standard.removePersistentDomain(forName: name)
      }
    }
  }

  public nonisolated enum UITestModeError: ShadowError, Equatable {
    case cloudKitSyncUnavailable

    public var code: String {
      switch self {
      case .cloudKitSyncUnavailable: "uitest-mode.cloudkit-sync-unavailable"
      }
    }

    public var errorDescription: String? {
      switch self {
      case .cloudKitSyncUnavailable: "CloudKit sync is not available to UI tests yet; launch with -ShadowUITestSync inert."
      }
    }
  }
#endif
