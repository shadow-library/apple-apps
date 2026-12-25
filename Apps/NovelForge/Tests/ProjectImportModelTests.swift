import Foundation
import NovelForgeCore
import ShadowAppShell
import ShadowStore
import ShadowTestSupport
import Testing

@testable import NovelForge

@MainActor
@Suite("ProjectImportModel", TestTimeLimit.standard)
struct ProjectImportModelTests {
  private let directory = FileManager.default.temporaryDirectory.appending(path: "ProjectImportModelTests-\(UUID().uuidString)", directoryHint: .isDirectory)

  private func archive() async throws -> (file: URL, novel: UUID) {
    let world = try await AmendWorld.make()
    try await world.final(1, title: "One", body: "First chapter.")
    let archive = try await world.store.exportProject(novel: world.novel, appVersion: "1")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let file = directory.appending(path: archive.filename, directoryHint: .notDirectory)
    try archive.bytes.write(to: file)
    return (file, world.novel)
  }

  private func holds(_ novel: UUID, in store: VaultStore) async throws -> Bool {
    try await store.read { transaction in
      guard case .absent = try NovelRecord.read(id: novel, in: transaction) else { return true }
      return false
    }
  }

  @Test("should import the project it showed even though closing the dialog came before the button's action")
  func shouldImportAfterTheDialogClosed() async throws {
    let (file, novel) = try await archive()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = try NovelForgeStore.openInMemory()
    let model = ProjectImportModel(store: store)

    await model.choose(file)
    let preview = try #require(model.preview)
    #expect(preview.novel == novel && preview.chapters == 1)
    model.dialogClosed()
    let imported = await model.confirm(preview)

    #expect(imported == novel && model.failure == nil && !model.isWorking)
    #expect(try await holds(novel, in: store))
  }

  @Test("should import nothing when the dialog is cancelled")
  func shouldImportNothingWhenCancelled() async throws {
    let (file, novel) = try await archive()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = try NovelForgeStore.openInMemory()
    let model = ProjectImportModel(store: store)

    await model.choose(file)
    model.cancel(try #require(model.preview))

    #expect(model.preview == nil && model.failure == nil)
    #expect(try await !holds(novel, in: store))
  }

  @Test("should refuse a project the library already holds, before asking")
  func shouldRefuseAProjectAlreadyHere() async throws {
    let (file, _) = try await archive()
    defer { try? FileManager.default.removeItem(at: directory) }
    let model = ProjectImportModel(store: try NovelForgeStore.openInMemory())

    await model.choose(file)
    _ = await model.confirm(try #require(model.preview))
    await model.choose(file)

    #expect(model.preview == nil && model.failure?.headline == ExportErrors.headline(code: "project_archive.novel_already_here"))
  }
}
