import Foundation
import ShadowCore
import ShadowTestSupport
import Testing

@testable import FolioCore

/// The files under `Fixtures/backup` are what version 1 wrote and never change: a later version adds its own beside them. They were made with
/// `FOLIO_BACKUP_RECORD=1`.
@Suite("Backup fixtures", TestTimeLimit.standard)
struct BackupFixtureTests {
  private static let isRecording = ProcessInfo.processInfo.environment["FOLIO_BACKUP_RECORD"] == "1"
  private static let backup = "backup/v1.foliobackup"
  private static let records = "backup/v1-records.txt"
  private static let pages = "backup/v1.foliopages"

  @Test(.enabled(if: isRecording)) func shouldRecordVersionOne() async throws {
    #expect(ArchiveManifest.version == 1)
    let sample = try await SampleWorkspace(try TestDesk())
    try FileManager.default.createDirectory(at: Fixture.url(Self.backup).deletingLastPathComponent(), withIntermediateDirectories: true)
    _ = try await BackupExporter(sample.desk.workspace, appVersion: "1.0").export(to: Fixture.url(Self.backup))
    _ = try await BundleArchive(sample.desk.workspace, appVersion: "1.0").save([sample.root], templates: [sample.template], to: Fixture.url(Self.pages))
    try Data((try await sample.desk.workspace.storedText() + "\n").utf8).write(to: Fixture.url(Self.records))
  }

  @Test(.disabled(if: isRecording)) func shouldRestoreABackupOfVersionOne() async throws {
    let summary = try await BackupReader.inspect(Fixture.url(Self.backup))
    #expect(summary.workspaceName == "Notes" && summary.created == TestDesk.start && summary.appVersion == "1.0" && summary.counts.pages == 2 && summary.files == 3)
    let desk = try TestDesk()
    let restored = try await BackupRestorer(desk.workspace).restoreExactly(from: Fixture.url(Self.backup))
    #expect(restored.missing.isEmpty)
    #expect(try await desk.workspace.storedText() + "\n" == String(decoding: Fixture.data(Self.records), as: UTF8.self))
    let project = try #require(try await desk.workspace.pages(titled: "Project").first)
    let picture = try #require(try await desk.workspace.read { try $0.bundle(of: [project.id]) }.files.first)
    #expect(try await desk.workspace.bytes(of: picture.blob) == Data("a picture".utf8))
  }

  /// A difference here means the format changed: raise its version, record a fixture of the new one and keep reading this one.
  @Test(.disabled(if: isRecording)) func shouldStillWriteVersionOne() async throws {
    let desk = try TestDesk()
    _ = try await BackupRestorer(desk.workspace).restoreExactly(from: Fixture.url(Self.backup))
    let folder = try ArchiveFolder()
    let written = try await BackupExporter(desk.workspace, appVersion: "1.0").export(to: folder.file("a.foliobackup"))
    #expect(try Self.entries(written.url) == Self.entries(Fixture.url(Self.backup)))
  }

  @Test(.disabled(if: isRecording)) func shouldBringInPagesOfVersionOne() async throws {
    let desk = try TestDesk()
    let copied = try await BundleArchive(desk.workspace, appVersion: "2").bringIn(from: Fixture.url(Self.pages))
    #expect(copied.pages == 4 && copied.templates.count == 1 && copied.missing.isEmpty)
    let bundle = try await desk.workspace.read { try $0.bundle(of: copied.roots) }
    #expect(bundle.pages.values.map(\.page.title).sorted() == ["Project", "Row", "Subpage", "Tasks"])
    #expect(try await desk.workspace.bytes(of: try #require(bundle.files.first).blob) == Data("a picture".utf8))
  }

  /// Every entry's text or bytes, without the schema's version, which grows by itself.
  private static func entries(_ url: URL) throws -> [String: Data] {
    let zip = try ZipArchive(contentsOf: url, maximumBytes: .max, maximumEntries: .max)
    return try zip.entries.mapValues { entry in
      let content = try zip.contents(of: entry, maximumBytes: .max)
      guard entry.name == ArchiveManifest.fileName, var members = try CanonicalJSON.decode(content, mode: .lenient).objectValue else { return content }
      members["registry_version"] = nil
      return CanonicalJSON.encode(.object(members))
    }
  }
}
