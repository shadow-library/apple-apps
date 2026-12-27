import Foundation
import ShadowCore
import ShadowStore
import ShadowSync
import Synchronization
import Testing

@testable import FolioCore

/// A clean-up leaves alone what a restore in the same process is writing, which it knows by its id. So these run one after the other, with ids that no other test has.
@Suite("Stopped restores", .serialized, TestTimeLimit.property)
struct StoppedRestoreTests {
  private let folder: ArchiveFolder
  private let sample: SampleWorkspace
  private let archive: URL

  init() async throws {
    folder = try ArchiveFolder()
    sample = try await SampleWorkspace(try TestDesk(seed: 60))
    archive = try await BackupExporter(sample.desk.workspace, appVersion: "1").export(to: folder.file("good.foliobackup")).url
  }

  private func files(in directory: URL) throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false)).sorted() }

  /// What a disk holds when the process ends once the attachments are in place and before the records that name them.
  private func stopped(_ restore: (TestDesk, @escaping BackupProgressHandler) async throws -> Void) async throws -> FolioWorkspace {
    let desk = try TestDesk(seed: 61)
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
    let desk = try TestDesk(seed: 61)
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

  /// The app ends, or a write fails, after any of them. A page inside a template can have a lower id than the template's own.
  @Test func shouldLeaveNothingBehindWhereverACopyStops() async throws {
    let desk = try TestDesk()
    let inside = try await desk.addPage("Enclosure", [BlockBranch(Block(.paragraph, "words"))])
    try await desk.addPage("Deeper", in: .page(inside))
    var template = try await desk.templates.create(.page, named: "Letter")
    while template.root < inside { template = try await desk.templates.create(.page, named: "Letter") }
    try await desk.workspace.write { [template] _, transaction in try PageRecord.edit(inside, in: &transaction) { $0.place = PagePlace(.page(template.root), rank: .first) } }
    let database = try await desk.addPage("Tasks", variant: .database)
    _ = try await desk.addTemplate("Row", [BlockBranch(Block(.paragraph, "Steps"))], for: database)
    try await desk.addPage("One", in: .database(database))
    let url = try await BackupExporter(desk.workspace, appVersion: "1").export(to: folder.file("a.foliobackup")).url

    let other = try TestDesk(seed: 61)
    try await other.addPage("Kept")
    let before = try await other.workspace.state()
    let directory = other.directory
    let stops = Mutex([URL]())
    _ = try await ArchiveScratch.using(url, as: .backup, for: other.workspace) { reader, scratch in
      var copier = ContentCopier(reader, through: scratch, into: other.workspace, source: nil)
      copier.partRecords = 1
      return try await copier.copy(into: .workspace, folder: "Copy") { step in
        guard step.completed < step.total else { return }
        let copy = folder.file("stopped \(step.completed)")
        if (try? FileManager.default.copyItem(at: directory, to: copy)) != nil { stops.withLock { $0.append(copy) } }
      }
    }
    #expect(stops.withLock { $0 }.count > 5)
    for directory in stops.withLock({ $0 }) {
      let workspace = FolioWorkspace(try FolioStore.open(try #require(FolioVault(directory: directory))))
      #expect(try await workspace.read { reads in try PageForest(in: reads).live.map(\.title) } == ["Kept"], "\(directory.lastPathComponent)")
      _ = await WorkspaceUpkeep(workspace, steps: [.copies]).run()
      #expect(try await workspace.state() == before, "\(directory.lastPathComponent)")
    }
  }

  /// The trash can be emptied while a copy stands in it, here or on another device.
  @Test func shouldStopWhenItsPagesAreDeletedMeanwhile() async throws {
    let desk = try TestDesk()
    for index in 0..<8 { try await desk.addPage("Page \(index)") }
    let url = try await BackupExporter(desk.workspace, appVersion: "1").export(to: folder.file("a.foliobackup")).url
    let other = try TestDesk(seed: 61)
    try await other.addPage("Kept")
    let workspace = other.workspace
    await expect(code: .absent) {
      _ = try await ArchiveScratch.using(url, as: .backup, for: workspace) { reader, scratch in
        var copier = ContentCopier(reader, through: scratch, into: workspace, source: nil)
        copier.partRecords = 1
        return try await copier.copy(into: .workspace, folder: "Copy") { step in
          guard step.completed == 3 else { return }
          let emptied = DispatchSemaphore(value: 0)
          Task.detached {
            _ = try? await PageWrites(workspace).emptyTrash()
            emptied.signal()
          }
          emptied.wait()
        }
      }
    }
    #expect(try await workspace.read { try $0.all(PageRecord.self) }.map(\.title) == ["Kept"])
    #expect(try await UnfinishedCopies(workspace).cleanUp() == 0)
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
