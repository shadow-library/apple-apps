import FolioCore
import Foundation

/// How the owner wants it.
nonisolated struct ExportChoices: Equatable, Sendable {
  var kind = ExportKind.pdf
  var includesSubpages = true
  var includesAttachments = true
  var includesProperties = true
  /// The databases of the chosen rows instead of the rows.
  var takesDatabases = false
  var sheet = SheetSetup()
  /// Nil until the owner says: then it is there as soon as there are several pages to find one’s way through.
  var hasContents: Bool?
  var hasEveryRow = false
  var values = ValueText.Form.display
  var protectsFormulas = false

  func scope(of subject: ExportSubject) -> ExportScope {
    if subject.isWorkspace { return .workspace }
    if let database = subject.database { return .database(database) }
    switch kind {
    case .pages: return .pages(pages(of: subject), withSubpages: true)
    // The tables are all there is, so those in the pages inside belong to it.
    case .csv, .backup: return .pages(subject.pages, withSubpages: true)
    case .pdf, .markdown, .html: return .pages(subject.pages, withSubpages: subject.subpages != .asked || includesSubpages)
    }
  }

  /// What goes into a file of pages.
  func pages(of subject: ExportSubject) -> [PageID] {
    guard takesDatabases, !subject.databasesOfRows.isEmpty else { return subject.pages }
    return subject.databasesOfRows
  }

  /// Whether the attachments counted beforehand are those the file gets. A PDF holds only pictures, and fetches nothing else.
  var takesEveryAttachment: Bool {
    switch kind {
    case .csv, .pdf: false
    case .pages, .backup: true
    case .markdown, .html: includesAttachments
    }
  }

  var options: ExportOptions {
    var options = ExportOptions()
    options.includesAttachments = includesAttachments
    options.includesProperties = includesProperties
    options.values = values
    options.protectsFormulas = protectsFormulas
    if kind == .pdf, hasEveryRow { options.rowLimit = .max }
    return options
  }
}

/// The choices this device remembers from one export to the next.
nonisolated struct ExportMemory {
  private enum Key {
    static let pages = "com.shadow.apps.folio.export.format"
    static let workspace = "com.shadow.apps.folio.export.workspace-format"
    static let paper = "com.shadow.apps.folio.export.paper"
    static let margins = "com.shadow.apps.folio.export.margins"
  }

  let defaults: UserDefaults
  let locale: Locale

  func choices(for request: ExportRequest) -> ExportChoices {
    var choices = ExportChoices()
    switch request {
    case .workspace: choices.kind = kind(Key.workspace) ?? .backup
    case .pages: choices.kind = kind(Key.pages) ?? .pdf
    case .print:
      choices.kind = .pdf
      choices.includesSubpages = false
    }
    choices.sheet.paper = defaults.string(forKey: Key.paper).flatMap(SheetSetup.Paper.init) ?? .usual(in: locale)
    choices.sheet.margins = defaults.string(forKey: Key.margins).flatMap(SheetSetup.Margins.init) ?? .normal
    return choices
  }

  func keep(_ choices: ExportChoices, of request: ExportRequest) {
    switch request {
    case .workspace: defaults.set(choices.kind.rawValue, forKey: Key.workspace)
    case .pages: defaults.set(choices.kind.rawValue, forKey: Key.pages)
    case .print: break
    }
    guard choices.kind == .pdf else { return }
    if choices.sheet.paper == .usual(in: locale) { defaults.removeObject(forKey: Key.paper) } else { defaults.set(choices.sheet.paper.rawValue, forKey: Key.paper) }
    defaults.set(choices.sheet.margins.rawValue, forKey: Key.margins)
  }

  private func kind(_ key: String) -> ExportKind? { defaults.string(forKey: key).flatMap(ExportKind.init) }
}
