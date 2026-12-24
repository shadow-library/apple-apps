import FolioCore
import Foundation
import ShadowAppShell

/// Finds out what the chosen files are and what they would bring. Nothing is written.
nonisolated struct ImportReader: Sendable {
  enum Found: Sendable {
    /// One backup of a whole workspace, which is restored rather than imported.
    case backup(URL)
    case sources(ImportSources)
  }

  let workspace: FolioWorkspace

  /// Asks of every file whose it is. One that cannot be read stops only an import of nothing else.
  @concurrent
  func sort(_ files: ImportFiles, _ progress: @escaping ImportStepHandler) async throws -> Found {
    progress(ImportStep(.opening))
    try await files.bringHere()
    var sources = ImportSources()
    var backups = [ImportFinding.Place]()
    var unreadable = [ImportFinding.Place]()
    for url in files.urls {
      try Task.checkCancellation()
      let name = url.lastPathComponent
      switch await Self.kind(of: url) {
      case .backup:
        if files.urls.count == 1 { return .backup(url) }
        backups.append(ImportFinding.Place(file: name))
      case .pages:
        do {
          sources.packages.append(try await package(url, name, progress))
        } catch {
          try Task.checkCancellation()
          guard files.urls.count > 1 else { throw error }
          unreadable.append(ImportFinding.Place(file: name))
        }
      case .other: sources.others.append(url)
      }
    }
    if !backups.isEmpty { sources.findings.append(ImportFinding(.backupAside, backups)) }
    if !unreadable.isEmpty { sources.findings.append(ImportFinding(.pagesUnreadable, unreadable)) }
    return .sources(sources)
  }

  @concurrent
  func draft(_ sources: ImportSources, _ choices: ImportChoices, _ progress: @escaping ImportStepHandler) async throws -> ImportDraft {
    guard !sources.others.isEmpty else { return ImportDraft(sources, nil) }
    let options = ImportOptions(words: ImportWords.made, dayOrder: choices.dayOrder, hasHeaderRow: choices.hasHeaderRow)
    do {
      return ImportDraft(sources, try await Importer(workspace).plan(sources.others, options: options) { progress(ImportStep($0)) })
    } catch let error where error.reason == .importUnreadable && !(sources.packages.isEmpty && sources.findings.isEmpty) {
      // The importer was given this one alone and cannot know that there are others.
      var sources = sources
      let places = sources.others.map { ImportFinding.Place(file: $0.lastPathComponent) }
      sources.others = []
      sources.findings.append(ImportFinding(.warning(.unreadableFile), places))
      return ImportDraft(sources, nil)
    }
  }

  private enum Kind { case backup, pages, other }

  /// A damaged file of this app is not recognized by what is in it, and its name still says what it was.
  private static func kind(of url: URL) async -> Kind {
    switch await ImportSource.detect([url]) {
    case .backup: .backup
    case .pages: .pages
    case .files:
      switch url.pathExtension.lowercased() {
      case BackupExporter.fileExtension: .backup
      case BundleArchive.fileExtension: .pages
      default: .other
      }
    }
  }

  private func package(_ url: URL, _ name: String, _ progress: @escaping ImportStepHandler) async throws -> ImportPackage {
    let summary = try await BundleArchive.inspect(url) { progress(ImportStep($0)) }
    var outline = ImportOutline()
    outline.add(try await BundleArchive(workspace, appVersion: AppVersion().text).contents(of: url))
    return ImportPackage(url: url, name: name, summary: summary, outline: outline)
  }
}
