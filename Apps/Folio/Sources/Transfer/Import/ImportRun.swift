import FolioCore
import Foundation
import ShadowAppShell

/// What an import made, which is all that taking it back needs to know.
nonisolated struct ImportResult: Equatable, Sendable {
  var roots: [PageID] = []
  /// The outermost pages the files brought, which are in the new folder when there is one.
  var brought: [PageID] = []
  /// Every page there was when the files had just been written. Whatever else is among them later is the owner's own.
  var made: Set<PageID> = []
  var templates: [TemplateID] = []
  /// Those the workspace lacked before.
  var tags: [TagID] = []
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
      result.made = [made]
      target = .page(made)
      title = nil
    }
    let isGathered = !result.roots.isEmpty
    func add(_ roots: [PageID]) async throws {
      if !isGathered { result.roots += roots }
      result.brought += roots
      result.made.formUnion(roots)
      // In a task of its own: a stopped import has to know all the more what it made.
      result.made.formUnion(try await Task { [workspace] in try await workspace.read { reads in try reads.everyPage(inside: roots) } }.value)
    }
    if let plan = draft.plan, !plan.isEmpty {
      let outcome = try await Importer(workspace).apply(plan, into: target, folder: title) { progress(ImportStep($0)) }
      result.missing += outcome.missing
      result.tags += outcome.tags
      try await add(outcome.roots)
    }
    for package in draft.sources.packages {
      try Task.checkCancellation()
      let copied = try await BundleArchive(workspace, appVersion: AppVersion().text).bringIn(from: package.url, into: target, source: source) { progress(ImportStep($0)) }
      result.templates += copied.templates
      result.missing += copied.missing
      result.tags += copied.tags
      try await add(copied.roots)
    }
  }

  private func makeFolder(_ title: String) async throws -> PageID {
    let writes = PageWrites(workspace)
    if let parent = container.parent, try await workspace.read({ try $0.page(parent)?.variant.known }) != .folder {
      return try await writes.createPage(PageDraft(title: title), in: container).page
    }
    return try await writes.createFolder(titled: title, in: container)
  }

  /// Deletes for good what a stopped import made, except for pages the owner has put others into meanwhile, and says whether none of it is left. It runs to its
  /// end whether or not the import's own task was cancelled.
  static func takeBack(_ result: ImportResult, from workspace: FolioWorkspace) async -> Bool {
    guard !result.roots.isEmpty || !result.templates.isEmpty else { return true }
    let work = Task {
      let (writes, templates) = (PageWrites(workspace), TemplateWrites(workspace))
      let whole = try await writes.trash(result.roots, holdingOnly: result.made)
      let parts = try await writes.trash(result.brought, holdingOnly: result.made)
      try await writes.deleteForever(whole + parts)
      try await TagWrites(workspace).deleteUnused(result.tags)
      let deletable = try await workspace.read { reads in try result.templates.filter { try reads.template($0) != nil } }
      for template in deletable { try await templates.deleteForever(template) }
      return try await workspace.read { reads in try reads.everyPage(inside: Array(result.made)).isEmpty }
    }
    return if case .success(let isGone) = await work.result { isGone } else { false }
  }
}

/// Taking back a finished import: its pages go to the trash, where they can still be fetched from, and its templates are deleted as any other. The tags it made stay, or
/// pages that are taken out of the trash later would be without theirs. What the owner has deleted before is passed over.
nonisolated struct ImportUndo: Sendable {
  /// What there was to take away, which is what comes back.
  struct Taken: Equatable, Sendable {
    var pages: [PageID]
    var templates: [TemplateID]

    var isEmpty: Bool { pages.isEmpty && templates.isEmpty }
  }

  let workspace: FolioWorkspace
  let result: ImportResult

  func undo() async throws -> Taken {
    var taken = try await workspace.read { [result] reads in
      Taken(pages: try result.roots.filter { try reads.page($0) != nil }, templates: try result.templates.filter { try reads.template($0) != nil })
    }
    taken.pages = try await PageWrites(workspace).trash(taken.pages)
    for template in taken.templates { try await TemplateWrites(workspace).delete(template) }
    return taken
  }

  func redo(_ taken: Taken) async throws {
    if !taken.pages.isEmpty { try await PageWrites(workspace).restore(taken.pages) }
    for template in taken.templates { try await TemplateWrites(workspace).restore(template) }
  }
}
