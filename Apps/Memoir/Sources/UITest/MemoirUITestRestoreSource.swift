#if DEBUG
  import Foundation
  import MemoirCore
  import ShadowAppShell
  import ShadowStore

  /// Debug builds only: under a UI test, onboarding's "Restore from an Export…" hands `RestoreModel` an archive the app exports from a seeded scenario into
  /// its own temporary folder, since a flow cannot drive the system's file picker.
  nonisolated enum MemoirUITestRestoreSource {
    static let scenario = MemoirUITestScenario.everythingDefault

    static var directory: URL {
      FileManager.default.temporaryDirectory.appending(path: "\(AppIdentity.memoir.id)\(UITestMode.defaultsSuffix).restore-source", directoryHint: .isDirectory)
    }

    static func archive(appVersion: String) async -> Result<URL, any Error> {
      do {
        let stores = try MemoirStores.openInMemory()
        defer { for kind in MemoirStoreKind.allCases { try? stores.store(kind).close() } }
        try await scenario.seed(stores)
        let archive = try await MemoirExporter.archive(of: stores, at: scenario.anchor, appVersion: appVersion, into: MemoirExports(directory: directory))
        return .success(archive.url)
      } catch {
        return .failure(error)
      }
    }
  }
#endif
