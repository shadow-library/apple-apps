import Foundation
import ShadowCore
import ShadowStore
import ShadowSync
import Testing

@testable import FolioCore

@Suite("Lossless backups", TestTimeLimit.property)
struct LosslessBackupTests {
  private func fields(_ desk: TestDesk) async throws -> [FolioKind: [[String: JSONValue]]] {
    try await desk.workspace.store.read { transaction in
      let kinds = try EntityArchive.kinds(of: FolioSchema.entities, in: transaction, including: { _, _ in true })
      return Dictionary(uniqueKeysWithValues: kinds.compactMap { kind in FolioKind(rawValue: kind.kind).map { ($0, kind.entries.map { $0.fields ?? [:] }) } })
    }
  }

  /// What is compared below is worth something only while it leaves nothing out.
  @Test func shouldHoldEveryKindFieldAndType() async throws {
    let records = try await fields(try await FullWorkspace(try TestDesk(), later: true).desk)
    for kind in FolioKind.allCases {
      guard case .record(let rules) = FolioSchemaRules.schema(of: kind).shape else { continue }
      let filled = Set(try #require(records[kind]).flatMap(\.keys))
      #expect(filled == Set(rules.keys), "\(kind)")
    }
    func names(_ kind: FolioKind, _ field: String) -> Set<String> { Set((records[kind] ?? []).compactMap { $0[field]?.stringValue }) }
    #expect(names(.page, PageField.variant.rawValue) == Set(PageVariant.allCases.map(\.rawValue)))
    #expect(names(.block, BlockField.type.rawValue) == Set(BlockType.allCases.map(\.rawValue) + ["hologram"]))
    #expect(names(.property, PropertyField.type.rawValue) == Set(PropertyType.allCases.map(\.rawValue)))
    #expect(names(.view, ViewField.layout.rawValue) == Set(ViewLayout.allCases.map(\.rawValue) + ["globe"]).subtracting(["board"]))
    #expect(names(.template, TemplateField.variant.rawValue) == Set(TemplateVariant.allCases.map(\.rawValue)))
  }

  /// The digests of a second backup say that every record is the same to the byte.
  @Test(arguments: [false, true]) func shouldRestoreEveryRecordToTheByte(later: Bool) async throws {
    let full = try await FullWorkspace(try TestDesk(), later: later)
    let folder = try ArchiveFolder()
    let result = try await BackupExporter(full.desk.workspace, appVersion: "1").export(to: folder.file("a.foliobackup"))
    #expect(result.summary.files == full.blobs.count && result.summary.missing.isEmpty && result.summary.newerChanges == 0)
    let other = try TestDesk(seed: 2)
    let restored = try await BackupRestorer(other.workspace).restoreExactly(from: result.url)
    #expect(restored.missing.isEmpty)
    #expect(try await other.workspace.state() == full.desk.workspace.state())
    for blob in full.blobs { #expect(try await other.workspace.bytes(of: blob) == full.desk.workspace.bytes(of: blob)) }
    let again = try await BackupExporter(other.workspace, appVersion: "1").export(to: folder.file("b.foliobackup"))
    let (first, second) = (try ArchiveReader(result.url, as: .backup).manifest, try ArchiveReader(again.url, as: .backup).manifest)
    #expect(first.parts == second.parts && first.files == second.files && first.counts == second.counts)
    try await FolioReconcilerTests.expectEqualToRebuild(other.workspace.store)
  }

  /// The backups the app makes by itself name the attachments and leave them in the workspace.
  @Test func shouldRestoreAnAutomaticBackupToTheByte() async throws {
    let full = try await FullWorkspace(try TestDesk(), later: true)
    let folder = try ArchiveFolder()
    let backups = SafetyBackups(full.desk.workspace, in: folder.file("Backups"), appVersion: "1")
    let entry = try await backups.make(.restore)
    guard case .usable(let summary) = entry.state else {
      Issue.record("It was just made")
      return
    }
    #expect(summary.listed == full.blobs.count && summary.files == 0)
    let other = try TestDesk(seed: 2)
    #expect(try await backups.restoreExactly(entry, into: other.workspace).missing.isEmpty)
    #expect(try await other.workspace.state() == full.desk.workspace.state())
    for blob in full.blobs { #expect(try await other.workspace.bytes(of: blob) == full.desk.workspace.bytes(of: blob)) }
  }

  /// A copy has new ids, and says the rest as the backup does.
  @Test(arguments: [false, true]) func shouldCopyEveryRecordWithNothingButItsIDsChanged(later: Bool) async throws {
    let full = try await FullWorkspace(try TestDesk(), later: later)
    let folder = try ArchiveFolder()
    let url = try await BackupExporter(full.desk.workspace, appVersion: "1").export(to: folder.file("a.foliobackup")).url
    let other = try TestDesk(seed: 2)
    let copied = try await BackupRestorer(other.workspace).restoreAsCopy(from: url, folder: "Copy")
    let templates = try await other.workspace.read { try $0.templates() }
    #expect(copied.missing.isEmpty && templates.count == TemplateVariant.allCases.count)
    #expect(Set(copied.templates) == Set(templates.filter { $0.database == nil }.map(\.id)) && copied.templates.count < templates.count)
    let (before, after) = (try await fields(full.desk), try await fields(other))
    for kind in [FolioKind.block, .property, .option, .cell, .view, .pageTag, .tag, .template, .page] {
      let (expected, found) = (Self.comparable(before[kind] ?? [], kind), Self.comparable(after[kind] ?? [], kind))
      #expect(expected == found.filter { !$0.contains(#""title":"Copy""#) }, "\(kind)")
    }
    for kind in [FolioKind.version, .conflict, .settings] { #expect(after[kind]?.isEmpty == true) }
    let page = try #require(try await other.workspace.pages(titled: FullWorkspace.words).first)
    let names = try await other.workspace.read { reads in try reads.bundle(of: [page.id]) }
    #expect(names.pages[page.id]?.tags.compactMap { names.tags[$0]?.name } == ["tag 2", "tag 1", "tag 0"])
    try await FolioReconcilerTests.expectEqualToRebuild(other.workspace.store)
  }

  /// The records as text, without what a copy changes on purpose: ids, places, the versions of texts, and the clocks and places of what starts again.
  private static func comparable(_ records: [[String: JSONValue]], _ kind: FolioKind) -> [String] {
    records.filter { !CommonField.isRemoved($0[CommonField.removed.rawValue]) && ($0[PageField.trashed.rawValue]?.isNull ?? true) }.map { record in
      var fields = record
      fields[CommonField.naturalKey.rawValue] = nil
      for (name, value) in fields where value.isNull { fields[name] = nil }
      // Said nothing: a cell that was emptied.
      if fields.isEmpty { return "" }
      switch kind {
      case .page: for field in [PageField.place, .favorite] { fields[field.rawValue] = nil }
      case .pageTag: fields = ["tagged": true]
      case .template:
        fields[TemplateField.rank.rawValue] = nil
        fields[TemplateField.recurrence.rawValue] = fields[TemplateField.recurrence.rawValue].map { without(["paused"], $0) }
      case .block:
        for field in [BlockField.text, .attributes, .place] { fields[field.rawValue] = fields[field.rawValue].map { without(["version", "versions", "rank"], $0) } }
      default: break
      }
      return String(decoding: CanonicalJSON.encode(JSONValue.object(fields).mappingStrings(masked)), as: UTF8.self)
    }.filter { !$0.isEmpty }.sorted()
  }

  private static func without(_ names: Set<String>, _ json: JSONValue) -> JSONValue { .object((json.objectValue ?? [:]).filter { !names.contains($0.key) }) }

  private static func masked(_ text: String) -> String {
    text.replacing(/[0-9a-f]{64}/, with: "*").replacing(/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/, with: "#")
  }

  @Test func shouldCopyTheChoicesOfAPropertyThatIsASelectNoMore() async throws {
    let desk = try TestDesk()
    let writes = DatabaseWrites(desk.workspace)
    let page = try await PageWrites(desk.workspace).createDatabase(DatabaseDraft(title: "Tasks"), in: .workspace).page
    let property = try await writes.addProperty(PropertyDraft("Stage", .select), to: page)
    let option = try await writes.addOption(OptionDraft("Almost"), to: property)
    let row = try await PageWrites(desk.workspace).createRow(in: page, titled: "One")
    try await writes.set(.option(option), of: .property(property), in: [row])
    try await writes.changeType(of: property, to: .text)
    let folder = try ArchiveFolder()
    let url = try await BackupExporter(desk.workspace, appVersion: "1").export(to: folder.file("a.foliobackup")).url
    let other = try TestDesk(seed: 2)
    _ = try await BackupRestorer(other.workspace).restoreAsCopy(from: url, folder: "Copy")
    for workspace in [desk.workspace, other.workspace] {
      let copy = try #require(try await workspace.pages(titled: "One").first)
      let words = try await workspace.read { reads in
        let options = OptionList(try reads.all(OptionRecord.self))
        return try reads.cells(of: copy.id).map { CellConversion.plainText(of: $0.value, options: options) }
      }
      #expect(words == ["Almost"])
    }
  }
}
