import FolioCore
import Foundation

/// How to read what the files leave open.
nonisolated struct ImportChoices: Hashable, Sendable {
  /// Nil keeps dates such as 3/9/2026 as text.
  var dayOrder: ColumnTypeGuesser.DayOrder?
  /// Nil finds out from the table.
  var hasHeaderRow: Bool?
}

/// A file of pages this app saved, read through and found to be whole.
nonisolated struct ImportPackage: Sendable {
  let url: URL
  let name: String
  let summary: BackupSummary
  let outline: ImportOutline
}

/// The chosen files, each with whoever can read it.
nonisolated struct ImportSources: Sendable {
  var packages: [ImportPackage] = []
  var others: [URL] = []
  /// What is set aside before anything is read.
  var findings: [ImportFinding] = []
}

nonisolated struct ImportTotals: Equatable, Sendable {
  var pages = 0
  var folders = 0
  var databases = 0
  var rows = 0
  var templates = 0
  var attachments = 0
  var attachmentBytes = 0

  /// Everything that will have a place in the sidebar or in a database.
  var records: Int { pages + folders + databases + rows }

  mutating func add(_ counts: ImportPlan.Counts) {
    pages += counts.pages
    folders += counts.folders
    databases += counts.databases
    rows += counts.rows
    attachments += counts.attachments
    attachmentBytes += counts.attachmentBytes
  }

  mutating func add(_ package: ImportPackage) {
    let folders = package.outline.lines.count { $0.variant == .folder }
    let counts = package.summary.counts
    self.folders += folders
    pages += max(counts.pages - folders, 0)
    databases += counts.databases
    rows += counts.rows
    templates += counts.templates
    attachments += package.summary.files
    attachmentBytes += package.summary.fileBytes
  }
}

/// All that is going to be imported, read and not yet written.
nonisolated struct ImportDraft: Sendable {
  let sources: ImportSources
  /// Nil when every file is one of this app's own.
  let plan: ImportPlan?
  let outline: ImportOutline
  let findings: [ImportFinding]
  let totals: ImportTotals

  init(_ sources: ImportSources, _ plan: ImportPlan?) {
    self.sources = sources
    self.plan = plan
    var outline = ImportOutline()
    var totals = ImportTotals()
    var others = sources.findings
    if let plan {
      outline.add(plan.outline)
      totals.add(plan.counts)
    }
    for package in sources.packages {
      outline.add(package.outline)
      totals.add(package)
      others.append(ImportFinding(.attachmentAbsent, package.summary.missing.map { ImportFinding.Place(file: package.name, detail: $0.name) }))
    }
    self.outline = outline
    self.totals = totals
    findings = ImportFinding.grouped(plan?.warnings ?? [], and: others)
  }

  var isEmpty: Bool { outline.isEmpty && totals.templates == 0 }

  /// What a folder for all of it could be called; nil when the files have no name together.
  var suggestedTitle: String? {
    if let plan { return sources.packages.isEmpty ? plan.suggestedTitle : nil }
    return sources.packages.count == 1 ? sources.packages.first.map { ($0.name as NSString).deletingPathExtension } : nil
  }

  /// Whether there are tables whose first row could be read in two ways.
  var hasPlainTables: Bool { plan.map { $0.origin == .files && $0.counts.databases > 0 } ?? false }
}
