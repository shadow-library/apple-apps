#if DEBUG
  import Foundation
  import AccrueCore
  import ShadowAppShell
  import ShadowStore

  /// Debug builds only: under a UI test, onboarding's "Restore from an Export…" hands `RestoreModel` an archive the app exports from a seeded scenario into
  /// its own temporary folder, since a flow cannot drive the system's file picker.
  nonisolated enum AccrueUITestRestoreSource {
    static let scenario = AccrueUITestScenario.everythingDefault

    static var directory: URL {
      FileManager.default.temporaryDirectory.appending(path: "\(AppIdentity.accrue.id)\(UITestMode.defaultsSuffix).restore-source", directoryHint: .isDirectory)
    }

    static func archive(appVersion: String) async -> Result<URL, any Error> {
      do {
        let store = try AccrueStore.openInMemory(wallClock: { scenario.anchor })
        defer { try? store.close() }
        try await scenario.seed(store)
        let archive = try await AccrueExporter.archive(of: store, at: scenario.anchor, appVersion: appVersion, into: AccrueExports(directory: directory))
        return .success(archive.url)
      } catch {
        return .failure(error)
      }
    }
  }
#endif
