import FolioCore
import Foundation
import ShadowSync

/// The editors of the pages on screen, one for each page however many windows show it. A page that was left keeps its editor for a while, so that going back finds its
/// undo steps and its place.
@MainActor
final class PageEditors {
  private static let kept = 8

  private let workspace: FolioWorkspace
  private let fetch: @Sendable (BlobID) async throws -> URL
  private var models: [PageID: PageEditorModel] = [:]
  private var views: [PageID: Int] = [:]
  /// Pages without a view, the one left last at the end.
  private var left: [PageID] = []
  /// What else is typed on a page and saved a moment later, for each view that shows it: its title and its summary.
  private var fields: [PageID: [UUID: () async -> Void]] = [:]

  init(workspace: FolioWorkspace, fetch: @escaping @Sendable (BlobID) async throws -> URL) {
    self.workspace = workspace
    self.fetch = fetch
  }

  func model(for page: PageID) -> PageEditorModel {
    if let model = models[page] { return model }
    let model = PageEditorModel(page: page, workspace: workspace, fetch: fetch)
    models[page] = model
    return model
  }

  /// Keeps the page open for as long as the task of a view runs: `.task { await editors.show(page) }`.
  func show(_ page: PageID) async {
    views[page, default: 0] += 1
    left.removeAll { $0 == page }
    model(for: page).start()
    while !Task.isCancelled { try? await Task.sleep(for: .seconds(3600)) }
    views[page, default: 1] -= 1
    guard views[page] == 0 else { return }
    views[page] = nil
    left.append(page)
    Task { await leave(page) }
  }

  /// Saves what is open and lets go of it, before the workspace closes.
  func close() async {
    for model in models.values {
      await model.close()
      model.stop()
    }
    models = [:]
    left = []
  }

  /// Saves one page, for what works on it as it is stored: history, export, moving its subpages.
  func flush(_ page: PageID) async {
    for save in (fields[page] ?? [:]).values { await save() }
    await models[page]?.flush()
  }

  /// Has `flush` save the fields above a page's text too. Nil when their view goes.
  func setFields(of page: PageID, in view: UUID, _ save: (() async -> Void)?) {
    fields[page, default: [:]][view] = save
    if fields[page]?.isEmpty == true { fields[page] = nil }
  }

  private func leave(_ page: PageID) async {
    await models[page]?.close()
    guard views[page] == nil else { return }
    models[page]?.stop()
    // What could not be saved stays, so that nothing is lost by looking at other pages.
    for oldest in left.dropLast(Self.kept) where models[oldest]?.editor.isDirty != true {
      models.removeValue(forKey: oldest)?.stop()
      left.removeAll { $0 == oldest }
    }
  }
}
