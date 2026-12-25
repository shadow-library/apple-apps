import FolioCore
import Foundation
import ShadowCore
import Testing

@testable import Folio

@Suite("Backups in settings", TestTimeLimit.standard)
@MainActor
struct BackupsModelTests {
  private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) }

  /// A list of as many backups as are asked for, made on one day.
  private func listed(_ count: Int = 1) async throws -> (model: BackupsModel, entries: [SafetyBackups.Entry], bench: TransferBench) {
    let bench = try TransferBench()
    let workspace = try bench.workspace("Notes")
    _ = try await bench.page("Plan", in: workspace)
    let backups = bench.backups(of: workspace)
    for _ in 0..<count { try await backups.make(.importing) }
    let model = BackupsModel(workspace: workspace, backups: backups)
    await model.load()
    return (model, try #require(model.entries), bench)
  }

  @Test("should make a file that holds the workspace, and clear it away once its screen has gone")
  func shouldMakeABackupToKeep() async throws {
    let bench = try TransferBench()
    let workspace = try bench.workspace("Notes")
    _ = try await bench.page("Plan", in: workspace)
    let model = BackupsModel(workspace: workspace, backups: bench.backups(of: workspace))
    model.backUp()
    #expect(model.making == .working)
    try await LibraryBench.until { model.making != .working }
    guard case .ready(let finished) = model.making else {
      Issue.record("There is no backup.")
      return
    }
    #expect(finished.file.kind == .backup && finished.file.bytes > 0 && exists(finished.file.url))
    #expect(finished.summary.counts.pages == 1 && finished.summary.missing.isEmpty)
    let summary = try await BackupReader.inspect(finished.file.url)
    #expect(summary.counts.pages == 1)
    model.leave()
    #expect(model.making == .idle)
  }

  @Test("should go back to where it was when the owner stops it")
  func shouldStop() async throws {
    let bench = try TransferBench()
    let workspace = try bench.workspace("Notes")
    _ = try await bench.page("Plan", in: workspace)
    let model = BackupsModel(workspace: workspace, backups: bench.backups(of: workspace))
    model.backUp()
    model.stop()
    #expect(model.isStopping)
    try await LibraryBench.until { model.making != .working }
    #expect(model.making == .idle && !model.isStopping)
  }

  @Test("should list the backups of this device and delete one")
  func shouldListAndDelete() async throws {
    let bench = try TransferBench()
    let workspace = try bench.workspace("Notes")
    _ = try await bench.page("Plan", in: workspace)
    let backups = bench.backups(of: workspace)
    try await backups.make(.importing)
    let model = BackupsModel(workspace: workspace, backups: backups)
    #expect(model.entries == nil)
    await model.load()
    let entry = try #require(model.entries?.first)
    #expect(entry.reason == .importing && exists(entry.url) && !entry.url.path().contains("Notes/"))
    model.delete(entry)
    #expect(model.entries == [] && !exists(entry.url) && model.failure == nil)
  }

  @Test("should make none of a workspace that holds nothing")
  func shouldLeaveOutAnEmptyWorkspace() async throws {
    let bench = try TransferBench()
    let workspace = try bench.workspace("Notes")
    let backups = bench.backups(of: workspace)
    try await backups.make(.importing)
    #expect(try await backups.entries().isEmpty && backups.revision == 0)
    _ = try await bench.page("Plan", in: workspace)
    try await backups.make(.importing)
    #expect(try await backups.entries().map(\.reason) == [.importing] && backups.revision == 1)
  }

  @Test("should back up once a day while it is on")
  func shouldBackUpDaily() async throws {
    let bench = try TransferBench()
    let workspace = try bench.workspace("Notes")
    _ = try await bench.page("Plan", in: workspace)
    let backups = bench.backups(of: workspace)
    backups.runIfDue()
    #expect(try await backups.entries().isEmpty)
    backups.start()
    #expect(backups.isOn)
    backups.runIfDue()
    try await LibraryBench.until { backups.revision == 1 }
    backups.runIfDue()
    try await Task.sleep(for: .milliseconds(200))
    #expect(try await backups.entries().map(\.reason) == [.daily])
    backups.stop()
  }

  @Test("should make none by itself once it is switched off, and remember that")
  func shouldRememberTheSwitch() async throws {
    let bench = try TransferBench()
    let workspace = try bench.workspace("Notes")
    _ = try await bench.page("Plan", in: workspace)
    let backups = bench.backups(of: workspace)
    backups.setOn(false)
    backups.start()
    backups.runIfDue()
    try await Task.sleep(for: .milliseconds(200))
    #expect(try await backups.entries().isEmpty && !bench.backups(of: workspace).isOn)
    try await backups.make(.restore)
    #expect(try await backups.entries().count == 1)
    backups.stop()
  }

  @Test("should leave no backup behind when the workspace itself is deleted")
  func shouldDeleteAll() async throws {
    let bench = try TransferBench()
    let workspace = try bench.workspace("Notes")
    _ = try await bench.page("Plan", in: workspace)
    let backups = bench.backups(of: workspace)
    try await backups.make(.restore)
    let entry = try #require(try await backups.entries().first)
    try await backups.deleteAll()
    #expect(!exists(entry.url.deletingLastPathComponent()))
    #expect(try await backups.entries().isEmpty)
  }

  @Test("should name a shared backup for the workspace and its day")
  func shouldNameASharedBackup() async throws {
    let bench = try TransferBench()
    let workspace = try bench.workspace("Notes")
    _ = try await bench.page("Plan", in: workspace)
    let backups = bench.backups(of: workspace)
    try await backups.make(.daily)
    let entry = try #require(try await backups.entries().first)
    guard case .usable(let summary) = entry.state else {
      Issue.record("The backup cannot be used.")
      return
    }
    let name = BackupWords.name(of: entry, summary)
    #expect(name.hasSuffix(".foliobackup") && name != entry.id)
    #expect(BackupWords.detail(of: entry).components(separatedBy: " \u{B7} ").count == 3)
  }

  @Test("should share a backup of the list as a file with the name for the owner")
  func shouldShareUnderTheNameForTheOwner() async throws {
    let (model, entries, bench) = try await listed()
    let entry = try #require(entries.first)
    guard case .usable(let summary) = entry.state else {
      Issue.record("The backup cannot be used.")
      return
    }
    #expect(model.shared(entry).lastPathComponent == BackupWords.name(of: entry, summary))
    withExtendedLifetime(bench) {}
  }

  @Test("should share the whole backup")
  func shouldShareTheWholeBackup() async throws {
    let (model, entries, bench) = try await listed()
    let entry = try #require(entries.first)
    #expect(FileManager.default.contentsEqual(atPath: model.shared(entry).path(percentEncoded: false), andPath: entry.url.path(percentEncoded: false)))
    withExtendedLifetime(bench) {}
  }

  @Test("should share each of two backups of one day as a file of its own")
  func shouldShareTwoBackupsOfOneDay() async throws {
    let (model, entries, bench) = try await listed(2)
    try #require(entries.count == 2)
    #expect(model.shared(entries[0]) != model.shared(entries[1]))
    withExtendedLifetime(bench) {}
  }

  @Test("should go on sharing the same file when the list is read again")
  func shouldKeepTheSharedFile() async throws {
    let (model, entries, bench) = try await listed()
    let entry = try #require(entries.first)
    let shared = model.shared(entry)
    await model.load()
    #expect(model.shared(entry) == shared)
    withExtendedLifetime(bench) {}
  }

  @Test("should offer no copy of a backup that is deleted, but leave it to whoever still reads it")
  func shouldLeaveTheSharedFileToItsReader() async throws {
    let (model, entries, bench) = try await listed()
    let entry = try #require(entries.first)
    let shared = model.shared(entry)
    try #require(shared != entry.url && exists(shared))
    model.delete(entry)
    #expect(model.shared(entry) == entry.url)
    #expect(exists(shared))
    withExtendedLifetime(bench) {}
  }

  @Test("should share the backup itself while there is no copy of it")
  func shouldShareTheFileItselfWithoutACopy() async throws {
    let (_, entries, bench) = try await listed()
    let entry = try #require(entries.first)
    let workspace = try bench.workspace("Other")
    #expect(BackupsModel(workspace: workspace, backups: bench.backups(of: workspace)).shared(entry) == entry.url)
  }
}
