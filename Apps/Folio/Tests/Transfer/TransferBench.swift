import FolioCore
import Foundation
import ShadowCore

@testable import Folio

/// Workspaces on disk in a folder of the test's own, since backups are about files.
@MainActor
struct TransferBench {
  let root: TransferFolder
  let defaults: UserDefaults

  init() throws {
    root = try TransferFolder()
    defaults = try LibraryBench.defaults()
  }

  func workspace(_ name: String) throws -> FolioWorkspace {
    let directory = root.url.appending(path: "Vaults/\(name)", directoryHint: .isDirectory)
    return FolioWorkspace(try FolioStore.open(try FolioVaultOpener.vault(at: directory)))
  }

  func backups(of workspace: FolioWorkspace) -> AutomaticBackups { AutomaticBackups(workspace: workspace, defaults: defaults) }

  func page(_ title: String, in workspace: FolioWorkspace, _ container: PageContainer = .workspace) async throws -> PageID {
    try await PageWrites(workspace).createPage(PageDraft(title: title), in: container).page
  }

  func titles(in workspace: FolioWorkspace) async throws -> [String] {
    try await workspace.read { reads in try reads.pages(in: .workspace).map(\.title) }
  }

  func backup(of workspace: FolioWorkspace, named name: String = "Notes.foliobackup") async throws -> URL {
    let url = root.file(name)
    _ = try await BackupExporter(workspace, appVersion: "1.0").export(to: url)
    return url
  }
}
