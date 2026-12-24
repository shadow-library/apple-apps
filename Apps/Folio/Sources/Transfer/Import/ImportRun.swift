import FolioCore
import Foundation
import ShadowAppShell

/// What an import made, which is all that taking it back needs to know.
nonisolated struct ImportResult: Equatable, Sendable {
  var roots: [PageID] = []
  var templates: [TemplateID] = []
  var totals = ImportTotals()
  /// Attachments whose files could not be read after all.
  var missing: [MissingAttachment] = []
  let container: PageContainer

  /// Where to go to see it: the one page everything is in, or the place all of it went to.
  var place: FolioPlace {
    if roots.count > 1, let parent = container.parent { return .page(parent) }
    return roots.first.map(FolioPlace.page) ?? .templates
  }
}

nonisolated struct ImportStopped: Error {
  let cause: any Error
  /// Whether some of the pages are still there, since not even deleting them went well.
  let leftSome: Bool
}

/// Writes a draft into the workspace: all of it, or nothing.
nonisolated struct ImportRun: Sendable {
  let workspace: FolioWorkspace
  let draft: ImportDraft
  let container: PageContainer
  /// The title of a new folder for all of it.
  let folder: String?
  /// Backs the workspace up before a large import; nil once the owner chose to go on without that.
  let safeguard: (@Sendable () async throws -> Void)?
  /// Where an attachment may be that a file of pages lists without holding it.
  let source: AttachmentSource

  @concurrent
  func start(_ progress: @escaping ImportStepHandler) async throws(ImportStopped) -> ImportResult {
    var result = ImportResult(container: container)
    do {
      try await write(&result, progress)
      return result
    } catch {
      // What the owner stopped fails in the store's words as often as in the importer's.
      let cause: any Error = Task.isCancelled ? CancellationError() : error
      throw ImportStopped(cause: cause, leftSome: await !Self.takeBack(result, from: workspace))
    }
  }

  private func write(_ result: inout ImportResult, _ progress: @escaping ImportStepHandler) async throws {
    result.totals = draft.totals
    if let safeguard, ImportSafeguard.isNeeded(for: draft.totals) {
      progress(ImportStep(.safeguarding))
      do {
        try await safeguard()
      } catch {
        try Task.checkCancellation()
        throw FolioError(.importUnguarded, "The backup before the import failed.", cause: error)
      }
    }
    var target = container
    var title = folder
    // The importer makes the folder itself, in the write that brings the pages out. Files of pages know no folder, so it is there before them.
    if let folder, !draft.sources.packages.isEmpty {
      let made = try await makeFolder(folder)
      result.roots = [made]
      target = .page(made)
      title = nil
    }
    let isGathered = !result.roots.isEmpty
    if let plan = draft.plan, !plan.isEmpty {
      let outcome = try await Importer(workspace).apply(plan, into: target, folder: title) { progress(ImportStep($0)) }
      if !isGathered { result.roots += outcome.roots }
      result.missing += outcome.missing
    }
    for package in draft.sources.packages {
      try Task.checkCancellation()
      let copied = try await BundleArchive(workspace, appVersion: AppVersion().text).bringIn(from: package.url, into: target, source: source) { progress(ImportStep($0)) }
      if !isGathered { result.roots += copied.roots }
      result.templates += copied.templates
      result.missing += copied.missing
    }
  }

  private func makeFolder(_ title: String) async throws -> PageID {
    let writes = PageWrites(workspace)
    if let parent = container.parent, try await workspace.read({ try $0.page(parent)?.variant.known }) != .folder {
      return try await writes.createPage(PageDraft(title: title), in: container).page
    }
    return try await writes.createFolder(titled: title, in: container)
  }

  /// Deletes for good what a stopped import made. It runs to its end whether or not the import's own task was cancelled.
  private static func takeBack(_ result: ImportResult, from workspace: FolioWorkspace) async -> Bool {
    guard !result.roots.isEmpty || !result.templates.isEmpty else { return true }
    let work = Task {
      let writes = PageWrites(workspace)
      try await writes.trash(result.roots)
      try await writes.deleteForever(result.roots)
      for template in result.templates { try await TemplateWrites(workspace).deleteForever(template) }
    }
    return if case .success = await work.result { true } else { false }
  }
}

/// Taking back a finished import: its pages go to the trash, where they can still be fetched from, and its templates are deleted as any other.
nonisolated struct ImportUndo: Sendable {
  let workspace: FolioWorkspace
  let result: ImportResult

  func undo() async throws {
    if !result.roots.isEmpty { try await PageWrites(workspace).trash(result.roots) }
    for template in result.templates { try await TemplateWrites(workspace).delete(template) }
  }

  func redo() async throws {
    if !result.roots.isEmpty { try await PageWrites(workspace).restore(result.roots) }
    for template in result.templates { try await TemplateWrites(workspace).restore(template) }
  }
}
