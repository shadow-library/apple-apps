import FolioCore
import Foundation

/// A finished export and what has to be said about it.
nonisolated struct ExportOutcome: Equatable, Sendable {
  struct Counts: Equatable, Sendable {
    var pages = 0
    var databases = 0
    var rows = 0
    var attachments = 0
  }

  let kind: ExportKind
  let file: FinishedFile
  let counts: Counts
  /// How many sheets a PDF has.
  var sheets: Int?
  var missing: [String] = []
  var warnings: [ExportWarning] = []
  /// The workspace holds changes from a newer version of the app, which a backup made here lacks.
  var lacksNewerChanges = false
}

/// Makes one file of what was chosen, in the folder given.
nonisolated struct ExportJob: Sendable {
  typealias Report = @Sendable (TransferStep) -> Void

  let workspace: FolioWorkspace
  let subject: ExportSubject
  let choices: ExportChoices
  let source: AttachmentSource?
  let folder: TransferFolder
  var locale = Locale.autoupdatingCurrent

  @concurrent
  func run(_ report: @escaping Report) async throws -> ExportOutcome {
    switch choices.kind {
    case .markdown, .html, .csv: try await export(choices.kind.format ?? .markdown, report)
    case .pdf: try await makePDF(report)
    case .pages: try await bundle(report)
    case .backup: try await backUp(report)
    }
  }

  static func exporter(_ workspace: FolioWorkspace, locale: Locale = .autoupdatingCurrent) async throws(FolioError) -> Exporter {
    let weekday = try await workspace.read { reads in try reads.settings().weekStart } ?? DeviceWeek.start
    return Exporter(workspace, context: DatabaseContext(workspace.moment(), firstWeekday: weekday, locale: locale, formulas: FormulaEngine.compile), words: words)
  }

  private static var words: ExportWords {
    ExportWords(
      untitled: PageWords.untitled, workspace: PageWords.workspace, pages: String(localized: "Pages", table: "Transfer"), name: String(localized: "Name", table: "Transfer"),
      tags: String(localized: "Tags", table: "Transfer"), created: String(localized: "Created", table: "Transfer"), edited: String(localized: "Edited", table: "Transfer"),
      yes: String(localized: "Yes", table: "Transfer"), no: String(localized: "No", table: "Transfer")
    ) { shown, total in String(localized: "Rows shown: \(shown.formatted()) of \(total.formatted())", table: "Transfer") }
  }

  private func export(_ format: ExportFormat, _ report: @escaping Report) async throws -> ExportOutcome {
    let result = try await Self.exporter(workspace, locale: locale).export(
      choices.scope(of: subject), as: format, options: choices.options, to: folder.url, fetching: source, progress: { report(Self.step($0)) })
    let counts = result.counts
    return ExportOutcome(
      kind: choices.kind, file: FinishedFile(url: result.url, bytes: result.bytes, in: folder),
      counts: .init(pages: counts.pages, databases: counts.databases, rows: counts.rows, attachments: counts.attachments), missing: result.missing.map(\.name),
      warnings: result.warnings)
  }

  private func makePDF(_ report: @escaping Report) async throws -> ExportOutcome {
    let exporter = try await Self.exporter(workspace, locale: locale)
    let scope = choices.scope(of: subject)
    let document = try await exporter.printDocument(scope, options: choices.options) { report(Self.step($0)) }
    let pictures = try await exporter.pictures(of: document, fetching: source) { report(Self.step($0)) }
    let url = folder.file(ArchiveName.file(document.title, extension: "pdf", fallback: PageWords.untitled))
    let words = PrintWords(
      contents: String(localized: "Contents", table: "Transfer"), tags: String(localized: "Tags", table: "Transfer"), created: String(localized: "Created", table: "Transfer"),
      edited: String(localized: "Edited", table: "Transfer"))
    let hasContents = choices.hasContents == true && document.contents.count > 1
    let sheets = try await PDFRenderer(setup: choices.sheet, hasContents: hasContents, words: words, locale: locale).render(document, pictures: pictures.urls, to: url) {
      report(TransferStep(title: LocalizedStringResource("Laying out pages", table: "Transfer"), fraction: $0))
    }
    let bytes = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
    return ExportOutcome(
      kind: .pdf, file: FinishedFile(url: url, bytes: bytes, in: folder), counts: .init(), sheets: sheets, missing: pictures.missing.map(\.name), warnings: document.warnings)
  }

  private func bundle(_ report: @escaping Report) async throws -> ExportOutcome {
    let result = try await BundleArchive(workspace, appVersion: FolioServices.appVersion).save(
      choices.pages(of: subject), to: folder.file(BundleArchive.fileName(for: subject.title)), source: source, progress: { report(Self.step($0)) })
    return outcome(result)
  }

  private func backUp(_ report: @escaping Report) async throws -> ExportOutcome {
    let name = BackupExporter.fileName(for: subject.title, on: workspace.moment().today)
    return outcome(try await BackupExporter(workspace, appVersion: FolioServices.appVersion).export(to: folder.file(name), source: source, progress: { report(Self.step($0)) }))
  }

  private func outcome(_ result: BackupResult) -> ExportOutcome {
    let counts = result.summary.counts
    return ExportOutcome(
      kind: choices.kind, file: FinishedFile(url: result.url, bytes: result.bytes, in: folder),
      counts: .init(pages: counts.pages, databases: counts.databases, rows: counts.rows, attachments: result.summary.files),
      missing: result.summary.missing.map(\.name), lacksNewerChanges: result.summary.newerChanges > 0)
  }

  private static func step(_ progress: ExportProgress) -> TransferStep {
    let title =
      switch progress.stage {
      case .reading: LocalizedStringResource("Reading pages", table: "Transfer")
      case .attachments: LocalizedStringResource("Adding attachments", table: "Transfer")
      case .writing: LocalizedStringResource("Writing pages", table: "Transfer")
      }
    return TransferStep(title: title, fraction: progress.fraction < 1 ? progress.fraction : nil)
  }

  private static func step(_ progress: BackupProgress) -> TransferStep {
    let title =
      switch progress.stage {
      case .checking, .records: LocalizedStringResource("Writing pages", table: "Transfer")
      case .files: LocalizedStringResource("Adding attachments", table: "Transfer")
      }
    return TransferStep(title: title, fraction: progress.fraction < 1 ? progress.fraction : nil)
  }
}
