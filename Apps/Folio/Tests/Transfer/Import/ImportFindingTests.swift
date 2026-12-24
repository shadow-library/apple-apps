import FolioCore
import Foundation
import ShadowSync
import Testing

@testable import Folio

@MainActor
@Suite("ImportFinding", TestTimeLimit.quick)
struct ImportFindingTests {
  nonisolated private static let kinds = ImportWarning.Kind.allCases.map(ImportFinding.Kind.warning) + [.backupAside, .pagesUnreadable, .attachmentAbsent]

  @Test("should put all of one kind together, with what is lost first and what nobody needs last")
  func shouldGroup() {
    let found = ImportFinding.grouped(
      [
        ImportWarning(.hiddenFile, ".obsidian"), ImportWarning(.linkTargetMissing, "A.md", "B.md", count: 3), ImportWarning(.unreadableFile, "C.zip"),
        ImportWarning(.linkTargetMissing, "D.md", "E.md"),
      ], and: [ImportFinding(.backupAside, [ImportFinding.Place(file: "Whole.foliobackup")]), ImportFinding(.attachmentAbsent, [])])
    #expect(found.map(\.kind) == [.warning(.unreadableFile), .backupAside, .warning(.linkTargetMissing), .warning(.hiddenFile)])
    #expect(found.map(\.count) == [1, 1, 4, 1])
    #expect(found[2].places.map(\.file) == ["A.md", "D.md"])
  }

  @Test("should have words and an identifier of its own for every kind", arguments: kinds)
  func shouldWordEveryKind(_ kind: ImportFinding.Kind) {
    let finding = ImportFinding(kind, [ImportFinding.Place(file: "File", detail: "Detail")])
    #expect(!ImportWords.title(of: finding).isEmpty)
    #expect(!ImportWords.explanation(of: kind).isEmpty)
    let others = Self.kinds.filter { $0 != kind }
    #expect(!others.contains { ImportWords.explanation(of: $0) == ImportWords.explanation(of: kind) })
    #expect(!others.contains { ImportAccessibilityID.finding($0) == ImportAccessibilityID.finding(kind) })
  }

  @Test("should list every name for the clipboard, with the attachments that could not be read")
  func shouldListForTheClipboard() {
    let finding = ImportFinding(.warning(.unsupportedBlock), [ImportFinding.Place(file: "Page.html", detail: "form", count: 2)])
    let list = ImportWords.list([finding], missing: [MissingAttachment(id: BlobID.random(), name: "Plan.pdf")])
    #expect(list.contains("- Page.html \u{B7} form ("))
    #expect(list.contains("- Plan.pdf"))
  }
}
