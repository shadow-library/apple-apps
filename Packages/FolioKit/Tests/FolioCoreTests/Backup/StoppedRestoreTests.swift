import Foundation
import ShadowCore
import ShadowStore
import ShadowSync
import Synchronization
import Testing

@testable import FolioCore

@Suite("Stopped restores", TestTimeLimit.standard)
struct StoppedRestoreTests {
  private let folder: ArchiveFolder
  private let sample: SampleWorkspace
  private let archive: URL

  init() async throws {
    folder = try ArchiveFolder()
    sample = try await SampleWorkspace(try TestDesk())
    archive = try await BackupExporter(sample.desk.workspace, appVersion: "1").export(to: folder.file("good.foliobackup")).url
  }

  private func files(in directory: URL) throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false)).sorted() }

  /// What a disk holds when the process ends once the attachments are in place and before the records that name them.
  private func stopped(_ restore: (TestDesk, @escaping BackupProgressHandler) async throws -> Void) async throws -> FolioWorkspace {
    let desk = try TestDesk(seed: 2)
    let directory = desk.directory
    let copy = folder.file("stopped")
    try await restore(desk) { step in
      guard step.stage == .files, step.completed == step.total else { return }
      try? FileManager.default.copyItem(at: directory, to: copy)
    }
    return FolioWorkspace(try FolioStore.open(try #require(FolioVault(directory: copy))))
  }

  @Test(arguments: [true, false]) func shouldLeaveNoFileNobodyKnowsAfterTheEndOfTheProcess(isCopy: Bool) async throws {
    let workspace = try await stopped { desk, progress in
      if isCopy {
        _ = try await BackupRestorer(desk.workspace).restoreAsCopy(from: archive, folder: "Copy", progress: progress)
      } else {
        _ = try await BackupRestorer(desk.workspace).restoreExactly(from: archive, progress: progress)
      }
    }
    let blobs = try #require(workspace.store.blobDirectory)
    #expect(try !files(in: blobs).isEmpty)
    #expect(try await BackupRestorer(workspace).isEmpty())
    #expect(await WorkspaceUpkeep(workspace, steps: [.copies]).run()?.count(.copies) == 0)
    #expect(try files(in: blobs).isEmpty)
    // And the same file can be restored after all.
    let restored = try await BackupRestorer(workspace).restoreExactly(from: archive)
    #expect(restored.missing.isEmpty)
    #expect(try await UnfinishedCopies(workspace).cleanUp() == 0)
    #expect(try files(in: blobs).count == restored.summary.files)
  }

  /// Two windows that restore the same file at once: one is told that the workspace is no longer empty, and takes nothing from the other.
  @Test func shouldKeepTheAttachmentsWhenTwoWindowsRestoreAtOnce() async throws {
    let desk = try TestDesk(seed: 2)
    let restorer = BackupRestorer(desk.workspace)
    let archive = archive
    async let one = Self.outcome { try await restorer.restoreExactly(from: archive) }
    async let other = Self.outcome { try await restorer.restoreExactly(from: archive) }
    let outcomes = await [one, other]
    #expect(Set(outcomes) == [nil, .backupNotEmpty])
    let held = try await #require(desk.workspace.blobs).held(among: try ArchiveReader(archive, as: .backup).manifest.includedFiles.map(\.blob))
    #expect(try held.count == ArchiveReader(archive, as: .backup).manifest.includedFiles.count)
    #expect(try await desk.workspace.state() == sample.desk.workspace.state())
  }

  private static func outcome(_ body: () async throws -> RestoredBackup) async -> FolioError.Code? {
    do {
      _ = try await body()
      return nil
    } catch {
      return (error as? FolioError)?.reason ?? .unreadable
    }
  }

  @Test func shouldSayThatTheDiskIsFullWhoeverFindsOut() async throws {
    let full = StoreError.database("SQLite error 13: database or disk is full")
    let errors: [any Error] = [
      full, StoreError.aborted(full), BlobError.store(full), FolioError(.store, "x", cause: full), FolioError(.blob, "x", cause: BlobError.store(full)),
      NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC)),
    ]
    for error in errors { await expect(code: .backupNoSpace) { try await BackupWork.run { throw error } } }
    await expect(code: .store) { try await BackupWork.run { throw StoreError.database("SQLite error 11: malformed") } }
    await expect(code: .blob) { try await BackupWork.run { throw BlobError.file("x") } }
  }
}
