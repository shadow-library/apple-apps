import FolioCore
import Foundation

@testable import Folio

/// A workspace to import into and a folder for the files of a test, deleted with it.
@MainActor
final class ImportBench {
  let workspace: FolioWorkspace
  let folder: URL

  init() throws {
    workspace = FolioWorkspace(try FolioStore.openInMemory())
    folder = FileManager.default.temporaryDirectory.appending(path: "import-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  }

  deinit { try? FileManager.default.removeItem(at: folder) }

  func write(_ text: String, as path: String) throws -> URL {
    let url = folder.appending(path: path, directoryHint: .notDirectory)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: url)
    return url
  }

  /// A folder of notes with a subfolder, a table and a link that leads nowhere.
  func notes() throws -> URL {
    _ = try write("# Alpha\n\nSee [Beta](Inside/Beta.md) and [Gamma](Gamma.md).\n", as: "Notes/Alpha.md")
    _ = try write("# Beta\n\nText.\n", as: "Notes/Inside/Beta.md")
    _ = try write("Name,Date\nTrain,3/9/2026\nHotel,4/10/2026\n", as: "Notes/Costs.csv")
    return folder.appending(path: "Notes", directoryHint: .isDirectory)
  }

  /// A file of pages from another workspace, with a template beside them.
  func pages(_ name: String = "Saved.foliopages", titled title: String = "Saved") async throws -> URL {
    let other = FolioWorkspace(try FolioStore.openInMemory())
    let writes = PageWrites(other)
    let page = try await writes.createPage(PageDraft(title: title)).page
    _ = try await writes.createPage(PageDraft(title: "Under it"), in: .page(page))
    let template = try await TemplateWrites(other).create(from: page, named: "A template", including: TemplateParts()).id
    let url = folder.appending(path: name, directoryHint: .notDirectory)
    _ = try await BundleArchive(other, appVersion: "1.0").save([page], templates: [template], to: url)
    return url
  }

  func backup() async throws -> URL {
    let other = FolioWorkspace(try FolioStore.openInMemory())
    _ = try await PageWrites(other).createPage(PageDraft(title: "Whole"))
    let url = folder.appending(path: "Whole.foliobackup", directoryHint: .notDirectory)
    _ = try await BackupExporter(other, appVersion: "1.0").export(to: url)
    return url
  }

  func sources(_ urls: URL...) async throws -> ImportSources? {
    guard case .sources(let sources) = try await ImportReader(workspace: workspace).sort(ImportFiles(urls), { _ in }) else { return nil }
    return sources
  }

  func draft(_ urls: URL..., choices: ImportChoices = ImportChoices()) async throws -> ImportDraft {
    let reader = ImportReader(workspace: workspace)
    guard case .sources(let sources) = try await reader.sort(ImportFiles(urls), { _ in }) else { throw CocoaError(.fileReadUnknown) }
    return try await reader.draft(sources, choices, { _ in })
  }

  func run(
    _ draft: ImportDraft, into container: PageContainer = .workspace, folder: String? = nil, safeguard: (@Sendable () async throws -> Void)? = nil
  ) -> ImportRun {
    ImportRun(workspace: workspace, draft: draft, container: container, folder: folder, safeguard: safeguard) { _ in nil }
  }

  /// The titles in a container, in order.
  func titles(in container: PageContainer = .workspace) async throws -> [String] {
    try await workspace.read { reads in try reads.pages(in: container).filter { $0.trashedAt == nil }.map(\.title) }
  }

  func trashed() async throws -> Int { try await workspace.read { try TrashList.load(in: $0) }.items.count }
  func templates() async throws -> Int { try await workspace.read { try $0.templates() }.count }
}
