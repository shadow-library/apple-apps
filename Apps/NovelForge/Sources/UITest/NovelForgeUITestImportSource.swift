#if DEBUG
  import Foundation
  import NovelForgeCore
  import ShadowAppShell

  /// Debug builds only: under a UI test, Import Project hands `ProjectImportModel` this archive, since a flow cannot drive the system's file picker: the
  /// drafted-chapter novel, exported by the core as the owner's export is.
  nonisolated enum NovelForgeUITestImportSource {
    static let scenario = NovelForgeUITestScenario.draftedChapter

    static var directory: URL {
      FileManager.default.temporaryDirectory.appending(path: "\(AppIdentity.novelForge.id)\(UITestMode.defaultsSuffix).import-source", directoryHint: .isDirectory)
    }

    static func file() async -> Result<URL, any Error> {
      do {
        let store = try NovelForgeStore.openInMemory()
        try await scenario.seed(store)
        guard let novel = scenario.novel else { throw ExportError.noChapters }
        let archive = try await store.exportProject(novel: novel, appVersion: "0")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: archive.filename, directoryHint: .notDirectory)
        try archive.bytes.write(to: url, options: .atomic)
        return .success(url)
      } catch {
        return .failure(error)
      }
    }
  }
#endif
