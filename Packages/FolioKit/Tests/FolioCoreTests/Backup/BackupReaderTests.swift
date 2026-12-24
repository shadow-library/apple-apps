import Foundation
import ShadowCore
import ShadowStore
import ShadowSync
import Testing

@testable import FolioCore

@Suite("BackupReader", TestTimeLimit.property)
struct BackupReaderTests {
  private let folder: ArchiveFolder
  private let archive: URL

  init() async throws {
    folder = try ArchiveFolder()
    let sample = try await SampleWorkspace(try TestDesk())
    archive = try await BackupExporter(sample.desk.workspace, appVersion: "1").export(to: folder.file("good.foliobackup")).url
  }

  @Test func shouldSeeTheFilesAWorkspaceKeeps() async throws {
    #expect(Self.filesKept(by: try await SampleWorkspace(try TestDesk()).desk).count >= 3)
  }

  /// Both ways in refuse the file, and restoring leaves the workspace as empty as it was.
  private func expectRefused(_ url: URL, _ code: FolioError.Code, sourceLocation: SourceLocation = #_sourceLocation) async throws {
    await expect(code: code, sourceLocation: sourceLocation) { _ = try await BackupReader.inspect(url) }
    try await expectNotRestored(url, code, sourceLocation: sourceLocation)
  }

  private func expectNotRestored(_ url: URL, _ code: FolioError.Code, sourceLocation: SourceLocation = #_sourceLocation) async throws {
    let desk = try TestDesk(seed: 9)
    let restorer = BackupRestorer(desk.workspace)
    await expect(code: code, sourceLocation: sourceLocation) { _ = try await restorer.restoreExactly(from: url) }
    #expect(try await restorer.isEmpty(), sourceLocation: sourceLocation)
    #expect(Self.filesKept(by: desk).isEmpty, sourceLocation: sourceLocation)
    await expect(code: code, sourceLocation: sourceLocation) { _ = try await restorer.restoreAsCopy(from: url, folder: "Copy") }
    #expect(try await desk.workspace.read { try $0.all(PageRecord.self) }.isEmpty, sourceLocation: sourceLocation)
    #expect(Self.filesKept(by: desk).isEmpty, sourceLocation: sourceLocation)
  }

  private static func filesKept(by desk: TestDesk) -> [String] {
    guard let blobs = desk.workspace.store.blobDirectory else { return [] }
    return ((try? FileManager.default.subpathsOfDirectory(atPath: blobs.path(percentEncoded: false))) ?? []).filter { path in
      var isDirectory: ObjCBool = false
      _ = FileManager.default.fileExists(atPath: blobs.appending(path: path).path(percentEncoded: false), isDirectory: &isDirectory)
      return !isDirectory.boolValue
    }
  }

  @Test func shouldRefuseWhatIsNoBackup() async throws {
    try Data("words".utf8).write(to: folder.file("words"))
    try await expectRefused(folder.file("words"), .backupFormat)
    try Data().write(to: folder.file("empty"))
    try await expectRefused(folder.file("empty"), .backupFormat)
    try await expectRefused(folder.file("absent"), .backupFile)
    try await expectRefused(try folder.write("other.zip") { try $0.add(Data("x".utf8), as: "readme.txt") }, .backupFormat)
    try await expectRefused(try folder.write("json.zip") { try $0.add(Data(#"{"format":"something"}"#.utf8), as: "manifest.json") }, .backupFormat)
    try await expectRefused(try folder.write("broken.zip") { try $0.add(Data("{".utf8), as: "manifest.json") }, .backupDamaged)
  }

  @Test func shouldTellANewerVersionFromADamagedFile() async throws {
    try await expectRefused(
      try folder.rewritingManifest(archive, as: "newer") {
        $0["version"] = 2
        $0["records"] = "in a way only that version knows"
      }, .backupNewer)
    try await expectRefused(try folder.rewritingManifest(archive, as: "registry") { $0["registry_version"] = .int(Int64(FolioSchema.version + 1)) }, .backupNewer)
    try await expectRefused(try folder.rewritingManifest(archive, as: "zero") { $0["version"] = 0 }, .backupDamaged)
    try await expectRefused(try folder.rewritingManifest(archive, as: "none") { $0["records"] = nil }, .backupDamaged)
    try await expectRefused(try folder.rewritingManifest(archive, as: "pages") { $0["format"] = .string(ArchiveFormat.pages.rawValue) }, .backupOtherFormat)
  }

  @Test func shouldIgnoreAMemberItDoesNotKnow() async throws {
    let url = try folder.rewritingManifest(archive, as: "more") { $0["later"] = ["a": 1] }
    #expect(try await BackupReader.inspect(url).counts.pages == 2)
  }

  /// The app adds the counts up to say what is in a file.
  @Test func shouldNotBelieveCountsNoWorkspaceReaches() async throws {
    let url = try folder.rewritingManifest(archive, as: "many") { members in
      members["counts"] = .object(Dictionary(uniqueKeysWithValues: (members["counts"]?.objectValue ?? [:]).keys.map { ($0, .int(.max)) }))
      members["newer_changes"] = .int(.min)
    }
    let summary = try await BackupReader.inspect(url)
    #expect(summary.counts.pages == BackupCounts.maximum && summary.newerChanges == 0)
    #expect(summary.counts.pages + summary.counts.databases + summary.counts.rows == 3 * BackupCounts.maximum)
    let created = try folder.rewritingManifest(archive, as: "long ago") { $0["created_at"] = .int(.min) }
    let desk = try TestDesk(seed: 9)
    #expect(try await BackupRestorer(desk.workspace).restoreExactly(from: created).missing.isEmpty)
  }

  /// One is held whole in memory while it is checked, and a file can pack it a thousand times smaller.
  @Test func shouldRefuseAnAttachmentLargerThanAWorkspaceHolds() async throws {
    let blob = BlobID.random()
    let content = Data(count: 64 * 1024 * 1024 + 1)
    let digest = sha256Hex(content)
    let packed = try folder.rewrite(archive, as: "packed", { $1 }, adding: [ArchiveManifest.fileName(of: blob): content])
    let url = try folder.rewritingManifest(packed, as: "bomb") { members in
      let file: JSONValue = ["blob": blob.stored, "name": "zeros.bin", "state": "included", "bytes": .int(Int64(content.count)), "sha256": .string(digest)]
      members["files"] = .array((members["files"]?.arrayValue ?? []) + [file])
    }
    try await expectRefused(url, .backupTooLarge)
  }

  @Test func shouldRefuseAFileCutShortOrChanged() async throws {
    let whole = try Data(contentsOf: archive)
    try whole.dropLast(40).write(to: folder.file("cut"))
    try await expectRefused(folder.file("cut"), .backupFormat)

    let manifest = try ArchiveReader(archive, as: .backup).manifest
    let picture = ArchiveManifest.fileName(of: try #require(manifest.includedFiles.first { $0.name == "Picture.png" }).blob)
    let swapped = try folder.rewrite(archive, as: "swapped") { name, content in name == picture ? Data(content.reversed()) : content }
    try await expectRefused(swapped, .backupDamaged)
    let resized = try folder.rewrite(archive, as: "resized") { name, content in name == picture ? content + [0] : content }
    try await expectRefused(resized, .backupDamaged)
    let dropped = try folder.rewrite(archive, as: "dropped") { name, content in name == picture ? nil : content }
    try await expectRefused(dropped, .backupDamaged)
    let page = try #require(manifest.parts.first { $0.kind == .page }).name
    let edited = try folder.rewrite(archive, as: "edited") { name, content in
      name == page ? Data(String(decoding: content, as: UTF8.self).replacing("Project", with: "Projekt").utf8) : content
    }
    try await expectRefused(edited, .backupDamaged)
  }

  @Test func shouldCopyPastDamageInWhatACopyLeavesOut() async throws {
    let sample = try await SampleWorkspace(try TestDesk())
    let whole = try await BackupExporter(sample.desk.workspace, appVersion: "1").export(to: folder.file("whole")).url
    let body = ArchiveManifest.fileName(of: sample.versionBody)
    let damaged = try folder.rewrite(whole, as: "damaged") { name, content in name == body ? Data(content.reversed()) : content }
    await expect(code: .backupDamaged) { _ = try await BackupReader.inspect(damaged) }
    let desk = try TestDesk(seed: 9)
    await expect(code: .backupDamaged) { _ = try await BackupRestorer(desk.workspace).restoreExactly(from: damaged) }
    #expect(try await BackupRestorer(desk.workspace).restoreAsCopy(from: damaged, folder: "Copy").pages == 4)
  }

  @Test func shouldNeverCrashOnAFlippedByte() async throws {
    let whole = try Data(contentsOf: archive)
    let expected = try ArchiveReader(archive, as: .backup).manifest
    for offset in stride(from: 0, to: whole.count, by: 97) {
      var bytes = whole
      bytes[offset] ^= 0x41
      let url = folder.file("flipped")
      try bytes.write(to: url)
      do {
        let reader = try ArchiveReader(url, as: .backup)
        try reader.verify { _ in }
        #expect(reader.manifest == expected, "Only a byte that says nothing may go unseen: \(offset)")
      } catch let error as FolioError {
        #expect([.backupDamaged, .backupFormat, .backupTooLarge].contains(error.reason), "\(offset): \(error)")
      }
    }
  }

  @Test func shouldRefusePathsAndLinksThatLeaveTheFolder() async throws {
    let link = try linking(archive, "files/link")
    try await expectRefused(link, .backupDamaged)
    let escaping = try renaming(try folder.rewrite(archive, as: "extra", { $1 }, adding: ["zz/zz/zz": Data("x".utf8)]), "zz/zz/zz", to: "../../zz")
    try await expectRefused(escaping, .backupDamaged)
    let named = try folder.rewritingManifest(archive, as: "named") { members in
      guard case .array(var parts)? = members["records"], case .object(var part)? = parts.first else { return }
      part["name"] = "../records-001.json"
      parts[0] = .object(part)
      members["records"] = .array(parts)
    }
    try await expectRefused(named, .backupDamaged)
  }

  @Test func shouldReadABackupPackedAgainInAFolder() async throws {
    let zipped = try folder.rewrite(archive, as: "again.zip", { $1 }, adding: ["__MACOSX/manifest.json": Data("x".utf8), "good/.DS_Store": Data("x".utf8)], in: "good/")
    #expect(try await BackupReader.inspect(zipped) == BackupReader.inspect(archive))
    let two = try folder.rewrite(archive, as: "two.zip", { $1 }, adding: ["b/manifest.json": Data("{}".utf8)])
    try await expectRefused(two, .backupDamaged)
  }

  @Test func shouldRefuseRecordsTheSchemaDoesNotTake() async throws {
    func replacingPages(_ name: String, _ text: String) throws -> URL {
      let page = try #require(try ArchiveReader(archive, as: .backup).manifest.parts.first { $0.kind == .page }).name
      let content = Data(text.utf8)
      let changed = try folder.rewrite(archive, as: "changed") { entry, old in entry == page ? content : old }
      return try folder.rewritingManifest(changed, as: name) { members in
        guard case .array(let parts)? = members["records"] else { return }
        members["records"] = .array(
          parts.map { part in
            guard part["name"]?.stringValue == page, var changed = part.objectValue else { return part }
            changed["bytes"] = .int(Int64(content.count))
            changed["sha256"] = .string(sha256Hex(content))
            changed["entries"] = 1
            return .object(changed)
          })
      }
    }
    let id = PageID(UUID.v7()).text
    func part(_ fields: String, key: String? = nil, kind: String = "fo_page") -> String {
      #"{"entries":[{"fields":\#(fields),"key":"\#(key ?? id)"}],"kind":"\#(kind)","shape":"record","syncClass":"general"}"#
    }
    for (index, text) in [part(#"{"unheard_of":1}"#), part("{}"), part(#"{"title":"x"}"#, key: "not a key!"), part("{}", kind: "fo_tag"), "[]", "{"].enumerated() {
      try await expectNotRestored(try replacingPages("bad \(index)", text), .backupDamaged)
    }
  }

  /// The archive with one more entry that is a symbolic link, as a Unix zip tool would store it.
  private func linking(_ archive: URL, _ name: String) throws -> URL {
    let url = try folder.rewrite(archive, as: "link", { $1 }, adding: [name: Data("/etc/passwd".utf8)])
    var bytes = try Data(contentsOf: url)
    let header = try #require(bytes.range(of: Data(name.utf8), options: .backwards)).lowerBound - 46
    bytes[header + 5] = 3
    bytes[header + 40] = 0xFF
    bytes[header + 41] = 0xA1
    try bytes.write(to: url)
    return url
  }

  private func renaming(_ archive: URL, _ name: String, to other: String) throws -> URL {
    var bytes = try Data(contentsOf: archive)
    while let range = bytes.range(of: Data(name.utf8)) { bytes.replaceSubrange(range, with: Data(other.utf8)) }
    try bytes.write(to: archive)
    return archive
  }
}
