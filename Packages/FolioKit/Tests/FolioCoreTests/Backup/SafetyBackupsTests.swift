import Foundation
import ShadowCore
import ShadowSync
import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("SafetyBackups", TestTimeLimit.property)
struct SafetyBackupsTests {
  private let day: TimeInterval = 86_400

  private func backups(_ desk: TestDesk, _ folder: ArchiveFolder) -> SafetyBackups { SafetyBackups(desk.workspace, in: folder.file("Backups"), appVersion: "1") }

  @Test func shouldMakeOneBackupADay() async throws {
    let desk = try TestDesk()
    let folder = try ArchiveFolder()
    let backups = backups(desk, folder)
    #expect(try await backups.entries().isEmpty)
    #expect(try await backups.makeDaily() == nil, "There is nothing to keep yet")
    try await desk.addPage("Page")
    let first = try #require(try await backups.makeDaily())
    #expect(first.id == "folio-20260309-090000-000-daily.foliobackup" && first.created == desk.now && first.reason == .daily)
    desk.advance(by: 14 * 3600)
    #expect(try await backups.makeDaily() == nil)
    desk.advance(by: 3600)
    let second = try #require(try await backups.makeDaily())
    #expect(try await backups.entries() == [second, first])
    try backups.delete(second)
    try backups.delete(second)
    #expect(try await backups.entries() == [first])
  }

  @Test func shouldKeepAWeekOfDaysAndAMonthOfWeeks() async throws {
    let desk = try TestDesk()
    try await desk.addPage("Page")
    let folder = try ArchiveFolder()
    let backups = backups(desk, folder)
    for _ in 0..<60 {
      try await backups.makeDaily()
      desk.advance(by: day)
    }
    desk.advance(by: -day)
    let today = CivilDate(desk.now, in: .gmt)
    let days = try await backups.entries().map { CivilDate($0.created, in: .gmt) }
    let daily = (0..<7).map { today.adding(days: -$0) }
    let sundays = (1...4).map { today.startOfWeek(firstWeekday: 1).adding(days: -7 * $0 + 6) }
    #expect(days == Set(daily + sundays).sorted(by: >))
  }

  @Test func shouldKeepTheLatestFewOfEachReason() async throws {
    let desk = try TestDesk()
    try await desk.addPage("Page")
    let folder = try ArchiveFolder()
    let backups = backups(desk, folder)
    let restore = try await backups.make(.restore)
    for _ in 0..<5 {
      desk.advance(by: 60)
      try await backups.make(.importing)
    }
    let entries = try await backups.entries()
    #expect(entries.map(\.reason) == [.importing, .importing, .importing, .restore])
    #expect(entries.last == restore && entries.first?.created == desk.now)
  }

  @Test func shouldNotLetAWrongClockPushOutTheRest() async throws {
    let desk = try TestDesk()
    try await desk.addPage("Page")
    let folder = try ArchiveFolder()
    let backups = backups(desk, folder)
    desk.advance(by: 3000 * day)
    for _ in 0..<7 {
      try await backups.makeDaily()
      desk.advance(by: day)
    }
    desk.advance(by: -3007 * day)
    for _ in 0..<8 {
      try await backups.makeDaily()
      desk.advance(by: day)
    }
    let made = try await backups.entries()
    #expect(made.map(\.created) == (1...7).map { desk.now.addingTimeInterval(-Double($0) * day) })
  }

  @Test func shouldListWhatCannotBeUsedAndCarryOn() async throws {
    let desk = try TestDesk()
    try await desk.addPage("Page")
    let folder = try ArchiveFolder()
    let backups = backups(desk, folder)
    let broken = try #require(try await backups.makeDaily())
    try Data(contentsOf: broken.url).dropLast(30).write(to: broken.url)
    try Data("mine".utf8).write(to: broken.url.deletingLastPathComponent().appending(path: "notes.txt"))
    try Data("odd".utf8).write(to: broken.url.deletingLastPathComponent().appending(path: "folio-20261399-090000-000-daily.foliobackup"))
    let listed = try await backups.entries()
    #expect(listed.map(\.id) == [broken.id])
    guard case .unusable(let error)? = listed.first?.state else {
      Issue.record("A cut file is not usable")
      return
    }
    #expect(error.reason == .backupFormat)
    await expect(code: .backupFormat) { _ = try await backups.restoreAsCopy(broken, folder: "Copy") }

    desk.advance(by: 60)
    let again = try #require(try await backups.makeDaily(), "A backup that cannot be read is none")
    #expect(try await backups.entries().map(\.id) == [again.id, broken.id])
    desk.advance(by: 40 * day)
    let last = try #require(try await backups.makeDaily())
    #expect(try await backups.entries().map(\.id) == [last.id, again.id])
    #expect(FileManager.default.fileExists(atPath: folder.file("Backups/notes.txt").path(percentEncoded: false)))
  }

  @Test func shouldListAttachmentsAndShareThemWhenRestored() async throws {
    let sample = try await SampleWorkspace(try TestDesk())
    let workspace = sample.desk.workspace
    let folder = try ArchiveFolder()
    let backups = backups(sample.desk, folder)
    let entry = try await backups.make(.restore)
    guard case .usable(let summary) = entry.state else {
      Issue.record("It was just made")
      return
    }
    #expect(summary.files == 0 && summary.listed == 3 && summary.missing.isEmpty)
    let zip = try ZipArchive(contentsOf: entry.url, maximumBytes: .max, maximumEntries: .max)
    #expect(!zip.entries.keys.contains { $0.hasPrefix("files/") })

    try await workspace.write { _, transaction in for page in try IndexReads(transaction).all(PageRecord.self) { try PageRecord.purge(page.id.ref, in: &transaction) } }
    let copied = try await backups.restoreAsCopy(entry, folder: "Restored")
    #expect(copied.missing.isEmpty && copied.pages == 4)
    #expect(try await workspace.read { try $0.bundle(of: copied.roots) }.files.map(\.blob) == [sample.picture.blob])

    let fresh = try TestDesk(seed: 2)
    let restored = try await backups.restoreExactly(entry, into: fresh.workspace)
    #expect(restored.missing.isEmpty)
    for blob in sample.blobs { #expect(try await fresh.workspace.bytes(of: blob) == workspace.bytes(of: blob)) }
    #expect(try await fresh.workspace.read { try $0.page(sample.root) }?.title == "Project")
  }

  @Test func shouldTidyUpWhatAStopLeftOnlyOnceItIsOld() async throws {
    let desk = try TestDesk()
    try await desk.addPage("Page")
    let folder = try ArchiveFolder()
    let backups = backups(desk, folder)
    try await backups.make(.daily)
    let old = folder.file("Backups/\(ArchiveBuilder.partialPrefix)old")
    let fresh = folder.file("Backups/\(ArchiveBuilder.partialPrefix)fresh")
    for url in [old, fresh] { try Data("x".utf8).write(to: url) }
    try FileManager.default.setAttributes([.modificationDate: desk.now.addingTimeInterval(-2 * day)], ofItemAtPath: old.path(percentEncoded: false))
    try FileManager.default.setAttributes([.modificationDate: desk.now], ofItemAtPath: fresh.path(percentEncoded: false))
    try await backups.make(.restore)
    #expect(!FileManager.default.fileExists(atPath: old.path(percentEncoded: false)))
    #expect(FileManager.default.fileExists(atPath: fresh.path(percentEncoded: false)))
  }
}
