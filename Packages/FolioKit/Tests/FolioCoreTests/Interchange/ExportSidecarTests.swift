import Foundation
import ShadowCore
import ShadowSync
import Testing

@testable import FolioCore

@Suite("ExportSidecar", TestTimeLimit.quick)
struct ExportSidecarTests {
  @Test func shouldKeepWhatFilesHaveNoPlaceFor() throws {
    let (database, row, name, status) = (PageID.new(), PageID.new(), PropertyID.new(), PropertyID.new())
    let option = OptionRecord(id: .new(), property: status, name: "Done", color: .green, rank: .first)
    let content = DatabaseContent(
      properties: [
        PropertyRecord(id: name, database: database, name: "Notes", type: .text, rank: .first),
        PropertyRecord(id: status, database: database, name: "Status", type: .select, rank: .first),
      ], options: [option], views: [.fallback(of: database)])
    let tag = TagRecord(id: .new(), name: "work", color: .blue)
    let sidecar = ExportSidecar(
      roots: [database],
      items: [
        .init(
          PageRecord(id: database, variant: .database, createdAt: 1, title: "Tasks", place: PagePlace(.workspace, rank: .first)), folder: "Tasks", table: "Tasks.csv",
          database: content),
        .init(
          PageRecord(id: row, createdAt: 2, title: "Write", place: PagePlace(.database(database), rank: .first)), path: "Tasks/Write.md", tags: [tag.id],
          cells: [status: .option(option.id)], written: [status: "Done"], digest: sha256Hex(Data("x".utf8)),
          blocks: [BlockBranch(.text(.paragraph, "Colored"))], text: "---\ntitle: Write\n---\n\nColored\n"),
      ], tags: [tag], files: ["Attachments/a.png": FileReference(blob: .random(), name: "a.png", type: "public.png", bytes: 1)])
    let read = ExportSidecar(sidecar.encoded())
    #expect(read == sidecar)
    // Only a page whose file does not say all of it has the text of the file beside it.
    #expect(read?.items.map { $0.text != nil } == [false, true])
  }

  @Test(arguments: ["", "{}", "[1]", #"{"format":"other","version":1}"#, #"{"format":"com.shadow.apps.folio.export","version":2}"#])
  func shouldPassOverWhatNoExportWrote(text: String) {
    let read = ExportSidecar(Data(text.utf8))
    #expect(read == nil)
  }

  @Test func shouldLeaveOutWhatItCannotRead() throws {
    let data = Data(#"{"format":"com.shadow.apps.folio.export","version":1,"pages":[{"page":{"id":"no"}},7],"tags":[{}],"files":{"a":3}}"#.utf8)
    let read = try #require(ExportSidecar(data))
    #expect(read == ExportSidecar())
  }
}
