import FolioCore
import Foundation
import ShadowAppShell
import Testing

@testable import Folio

@Suite("Exporting", TestTimeLimit.standard)
@MainActor
struct ExportModelTests {
  private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) }

  private func model(_ request: ExportRequest, _ workspace: FolioWorkspace, _ bench: TransferBench) async -> ExportModel {
    let model = ExportModel(request: request, workspace: workspace, defaults: bench.defaults, locale: Locale(identifier: "en_US"))
    await model.look()
    return model
  }

  private func finished(_ model: ExportModel) async throws -> ExportOutcome {
    model.export()
    #expect(model.phase == .working && !model.canExport)
    try await LibraryBench.until { model.phase != .working }
    guard case .done(let outcome) = model.phase else {
      Issue.record("There is no file: \(model.phase)")
      throw CancellationError()
    }
    return outcome
  }

  @Test("should offer the formats there is something for")
  func shouldOfferFormats() async throws {
    let bench = try TransferBench()
    let workspace = try bench.workspace("Notes")
    let empty = await model(.workspace, workspace, bench)
    #expect(empty.phase == .ready && empty.kinds == [.backup] && empty.choices.kind == .backup)
    let page = try await bench.page("Plan", in: workspace)
    let one = await model(.pages([page]), workspace, bench)
    #expect(one.kinds == [.pdf, .markdown, .html, .pages] && one.overview?.counts.pages == 1)
    _ = try await PageWrites(workspace).createDatabase(DatabaseDraft(title: "Tasks"), in: .page(page))
    let two = await model(.pages([page]), workspace, bench)
    #expect(two.kinds == [.pdf, .markdown, .html, .csv, .pages])
    let whole = await model(.workspace, workspace, bench)
    #expect(whole.kinds == [.backup, .pdf, .markdown, .html, .csv])
    let print = await model(.print(page), workspace, bench)
    #expect(print.kinds == [.pdf])
  }

  @Test("should count again when the pages inside are left out")
  func shouldCountAgain() async throws {
    let bench = try TransferBench()
    let workspace = try bench.workspace("Notes")
    let page = try await bench.page("Plan", in: workspace)
    _ = try await bench.page("Part", in: workspace, .page(page))
    let model = await model(.pages([page]), workspace, bench)
    #expect(model.overview?.counts.pages == 2)
    let before = model.question
    model.choices.includesSubpages = false
    #expect(model.question != before)
    await model.look()
    #expect(model.overview?.counts.pages == 1)
  }

  @Test("should have a table of contents by itself only when there are several pages")
  func shouldDecideOnContents() async throws {
    let bench = try TransferBench()
    let workspace = try bench.workspace("Notes")
    let page = try await bench.page("Plan", in: workspace)
    let one = await model(.print(page), workspace, bench)
    #expect(!one.hasContents)
    _ = try await bench.page("Part", in: workspace, .page(page))
    let model = await model(.pages([page]), workspace, bench)
    #expect(model.hasContents)
    model.hasContents = false
    #expect(!model.hasContents && model.choices.hasContents == false)
  }

  @Test("should say what is wrong with a page that is gone, and look again when asked")
  func shouldRefuseAGonePage() async throws {
    let bench = try TransferBench()
    let workspace = try bench.workspace("Notes")
    let model = await model(.pages([PageID(UUID())]), workspace, bench)
    guard case .unusable(let failure) = model.phase else {
      Issue.record("It was not refused.")
      return
    }
    #expect(failure.headline == "This page is in the trash or was deleted.")
    let before = model.question
    model.lookAgain()
    #expect(model.phase == .opening && model.question != before)
  }

  @Test("should make each kind of file", arguments: ExportKind.allCases)
  func shouldExport(kind: ExportKind) async throws {
    let bench = try TransferBench()
    let workspace = try bench.workspace("Notes")
    let page = try await PageWrites(workspace).createPage(
      PageDraft(title: "Plan: a/b", icon: .emoji("🌱"), summary: "All of it", blocks: try MarkdownReader.read(PrintBench.sample).branches)
    ).page
    let database = try await PageWrites(workspace).createDatabase(DatabaseDraft(title: "Tasks"), in: .page(page)).page
    for index in 1...70 { _ = try await PageWrites(workspace).createRow(in: database, titled: "Row \(index)") }
    let model = await model(kind == .backup ? .workspace : .pages([page]), workspace, bench)
    model.choices.kind = kind
    let outcome = try await finished(model)
    #expect(outcome.kind == kind && exists(outcome.file.url) && outcome.file.bytes > 0 && outcome.missing.isEmpty && !outcome.lacksNewerChanges)
    #expect(!outcome.file.name.contains("/") && !outcome.file.name.contains(":"))
    switch kind {
    case .pdf:
      #expect(outcome.file.name == "Plan- a-b.pdf")
      #expect(try #require(outcome.sheets) >= 5)
    case .markdown, .html: #expect(outcome.file.kind == .zip && outcome.counts.rows == 70)
    case .csv: #expect(outcome.file.kind == .csv && outcome.counts.databases == 1)
    case .pages: #expect(try await BundleArchive.inspect(outcome.file.url).counts.rows == 70)
    case .backup: #expect(try await BackupReader.inspect(outcome.file.url).counts.pages == 1)
    }
    model.leave()
    #expect(exists(outcome.file.url))
  }

  @Test("should tell the size of a PDF as it is with its outline")
  func shouldTellTheSizeOfAPDF() async throws {
    let bench = try TransferBench()
    let workspace = try bench.workspace("Notes")
    let page = try await bench.page("Plan", in: workspace)
    _ = try await bench.page("Appendix", in: workspace, .page(page))
    let model = await model(.pages([page]), workspace, bench)
    model.choices.kind = .pdf
    let file = try await finished(model).file
    #expect(try Data(contentsOf: file.url).count == file.bytes)
  }

  @Test("should go back to the choices when the owner stops it, and leave nothing")
  func shouldStop() async throws {
    let bench = try TransferBench()
    let workspace = try bench.workspace("Notes")
    let page = try await bench.page("Plan", in: workspace)
    let model = await model(.pages([page]), workspace, bench)
    model.export()
    model.stop()
    #expect(model.isStopping)
    try await LibraryBench.until { model.phase != .working }
    #expect(model.phase == .ready && !model.isStopping && model.canExport)
  }

  @Test("should leave no PDF behind when it is stopped or cannot be written")
  func shouldLeaveNoPDF() async throws {
    let bench = try TransferBench()
    let workspace = try bench.workspace("Notes")
    let page = try await bench.page("Plan", in: workspace)
    let document = try await ExportJob.exporter(workspace).printDocument(.pages([page], withSubpages: true))
    let url = bench.root.file("Plan.pdf")
    let renderer = PDFRenderer(words: PrintBench.words)
    let work = Task {
      withUnsafeCurrentTask { $0?.cancel() }
      return try await renderer.render(document, pictures: [:], to: url)
    }
    await #expect(throws: CancellationError.self) { try await work.value }
    #expect(!exists(url))
    #expect(try await renderer.render(document, pictures: [:], to: url) == 1)
    #expect(exists(url))
  }
}
