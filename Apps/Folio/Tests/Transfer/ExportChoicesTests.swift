import CoreGraphics
import FolioCore
import Foundation
import Testing

@testable import Folio

@Suite("Export choices", TestTimeLimit.standard)
@MainActor
struct ExportChoicesTests {
  @Test("should ask about the pages inside only where there are any, and take a folder’s always")
  func shouldKnowWhatIsInside() async throws {
    let bench = try TransferBench()
    let workspace = try bench.workspace("Notes")
    let alone = try await bench.page("Alone", in: workspace)
    let parent = try await bench.page("Parent", in: workspace)
    let child = try await bench.page("Child", in: workspace, .page(parent))
    let folder = try await PageWrites(workspace).createFolder(titled: "Folder")
    var choices = ExportChoices()
    choices.kind = .markdown
    choices.includesSubpages = false
    let one = try await ExportSubject.read(.pages([alone]), in: workspace)
    #expect(one.subpages == .none && one.title == "Alone" && !one.isWorkspace)
    let two = try await ExportSubject.read(.pages([parent]), in: workspace)
    #expect(two.subpages == .asked)
    #expect(choices.scope(of: two) == .pages([parent], withSubpages: false))
    choices.includesSubpages = true
    #expect(choices.scope(of: two) == .pages([parent], withSubpages: true))
    choices.includesSubpages = false
    let three = try await ExportSubject.read(.pages([parent, folder]), in: workspace)
    #expect(three.subpages == .always && three.title == "2 pages")
    #expect(choices.scope(of: three) == .pages([parent, folder], withSubpages: true))
    _ = try await PageWrites(workspace).trash([child])
    #expect(try await ExportSubject.read(.print(parent), in: workspace).subpages == .none)
    #expect(choices.scope(of: try await ExportSubject.read(.workspace, in: workspace)) == .workspace)
  }

  @Test("should export a database as one, and offer it for a row that would lose its values")
  func shouldKnowDatabases() async throws {
    let bench = try TransferBench()
    let workspace = try bench.workspace("Notes")
    let database = try await PageWrites(workspace).createDatabase(DatabaseDraft(title: "Tasks")).page
    let row = try await PageWrites(workspace).createRow(in: database, titled: "Write")
    var choices = ExportChoices()
    #expect(choices.scope(of: try await ExportSubject.read(.pages([database]), in: workspace)) == .database(database))
    let subject = try await ExportSubject.read(.pages([row]), in: workspace)
    #expect(subject.databasesOfRows == [database] && subject.database == nil)
    choices.kind = .pages
    #expect(choices.pages(of: subject) == [row])
    choices.takesDatabases = true
    #expect(choices.pages(of: subject) == [database])
    #expect(try await ExportSubject.read(.pages([database, row]), in: workspace).databasesOfRows.isEmpty)
  }

  @Test("should promise attachments only to a file that gets all of them")
  func shouldKnowWhatIsAttached() {
    var choices = ExportChoices()
    let all = ExportKind.allCases.filter { kind in
      choices.kind = kind
      return choices.takesEveryAttachment
    }
    #expect(Set(all) == [.pages, .backup, .markdown, .html])
    choices.includesAttachments = false
    choices.kind = .html
    #expect(!choices.takesEveryAttachment)
  }

  @Test("should say that a page is gone")
  func shouldRefuseAGonePage() async throws {
    let bench = try TransferBench()
    let workspace = try bench.workspace("Notes")
    let error = await #expect(throws: FolioError.self) { try await ExportSubject.read(.pages([PageID(UUID())]), in: workspace) }
    #expect(error?.reason == .absent)
  }

  @Test("should remember the last format and paper, each kind of export by itself")
  func shouldRemember() throws {
    let memory = ExportMemory(defaults: try LibraryBench.defaults(), locale: Locale(identifier: "de_DE"))
    #expect(memory.choices(for: .workspace).kind == .backup)
    var choices = memory.choices(for: .pages([]))
    #expect(choices.kind == .pdf && choices.sheet == SheetSetup() && choices.includesSubpages)
    choices.sheet.paper = .letter
    choices.sheet.margins = .wide
    memory.keep(choices, of: .pages([]))
    choices.kind = .markdown
    memory.keep(choices, of: .pages([]))
    let next = memory.choices(for: .pages([]))
    #expect(next.kind == .markdown && next.sheet.paper == .letter && next.sheet.margins == .wide)
    #expect(memory.choices(for: .workspace).kind == .backup)
    let print = memory.choices(for: .print(PageID(UUID())))
    #expect(print.kind == .pdf && !print.includesSubpages && print.sheet.paper == .letter)
  }

  @Test("should begin with the paper of the country")
  func shouldKnowPaper() {
    #expect(SheetSetup.Paper.usual(in: Locale(identifier: "en_US")) == .letter)
    #expect(SheetSetup.Paper.usual(in: Locale(identifier: "es_MX")) == .letter)
    #expect(SheetSetup.Paper.usual(in: Locale(identifier: "en_GB")) == .a4)
    #expect(SheetSetup.Paper.usual(in: Locale(identifier: "de")) == .a4)
    for margins in SheetSetup.Margins.allCases {
      for isLandscape in [false, true] {
        let setup = SheetSetup(paper: .a4, isLandscape: isLandscape, margins: margins)
        #expect(CGRect(origin: .zero, size: setup.size).contains(setup.content) && setup.content.maxY <= setup.size.height - 46)
        #expect((setup.size.width > setup.size.height) == isLandscape)
      }
    }
  }

  @Test("should have words for every warning in every format, and name where it is")
  func shouldHaveWarningWords() {
    for code in ExportWarning.Code.allCases {
      for kind in ExportKind.allCases { #expect(String(localized: ExportWarningWords.text(code, in: kind)).hasSuffix(".")) }
    }
  }
}
