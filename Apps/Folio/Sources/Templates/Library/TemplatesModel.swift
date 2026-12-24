import FolioCore
import Foundation
import Observation
import ShadowAppShell
import ShadowDesignSystem

/// Everything the owner's templates and the built-in ones can do on their screen.
@MainActor
@Observable
final class TemplatesModel {
  nonisolated struct Library: Equatable, Sendable {
    /// Templates of one database's rows.
    nonisolated struct Rows: Equatable, Sendable, Identifiable {
      let database: PageSummary
      let templates: [TemplateSummary]
      let usual: TemplateID?

      var id: PageID { database.id }
    }

    let templates: [TemplateSummary]
    let rows: [Rows]
    let repeating: [RecurringPages.Item]
    let deletedCount: Int

    var isEmpty: Bool { templates.isEmpty && rows.isEmpty }

    static func load(on today: CivilDate, in reads: IndexReads) throws -> Library {
      var databases = [PageID]()
      for database in try reads.templates().compactMap(\.database) where !databases.contains(database) { databases.append(database) }
      let rows = try databases.compactMap { id -> Rows? in
        // A database inside a template has its rows' templates there, not among the owner's.
        guard try reads.isLive(id), let page = try reads.page(id) else { return nil }
        let loaded = try RowTemplates.load(for: id, in: reads)
        return Rows(database: PageSummary(page), templates: loaded.templates, usual: loaded.defaultTemplate)
      }
      let shown = Set(rows.flatMap(\.templates).map(\.id))
      let repeating = try RecurringPages.load(on: today, in: reads).items.filter { $0.template.database == nil || shown.contains($0.template.id) }
      return Library(
        templates: try TemplateList.load(in: reads).templates, rows: rows, repeating: repeating, deletedCount: try DeletedTemplates.load(in: reads).templates.count)
    }
  }

  @ObservationIgnored let services: FolioServices
  @ObservationIgnored let window: FolioWindowModel
  @ObservationIgnored let sketches: SketchCache
  let library = ReadObserver<Library>()
  var search = ""
  var using: TemplateUse?
  var isAdding: GalleryTemplate?
  var attempt = 0

  /// A template to start from, with where its page goes.
  struct TemplateUse: Identifiable, Hashable {
    let choice: TemplateChoice
    let target: TemplateTarget

    var id: TemplateChoice { choice }
  }

  struct Observing: Hashable {
    let day: CivilDate
    let attempt: Int
  }

  init(services: FolioServices, window: FolioWindowModel) {
    self.services = services
    self.window = window
    sketches = SketchCache(workspace: services.workspace)
  }

  private var workspace: FolioWorkspace { services.workspace }
  private var writes: TemplateWrites { TemplateWrites(workspace) }
  var observing: Observing { Observing(day: services.day.today, attempt: attempt) }

  func observe() async {
    let today = services.day.today
    await library.run { workspace.observe([.template, .page]) { reads in try Library.load(on: today, in: reads) } }
  }

  var words: [String] { search.split(whereSeparator: \.isWhitespace).map(String.init) }

  func matches(_ template: TemplateSummary) -> Bool { words.isEmpty || TemplateEntry.matches(words, name: template.name, summary: template.summary) }

  func create(_ variant: TemplateVariant) {
    window.perform(TemplateErrors.headline) { [writes, window] in
      let template = try await writes.create(variant, named: "", viewName: String(localized: "Table", table: "Templates"))
      window.navigator.push(.template(template.id))
    }
  }

  func use(_ template: TemplateSummary) {
    using = TemplateUse(choice: .own(template.id), target: .newPage(template.database.map { .database($0) } ?? .workspace))
  }

  /// A template that makes pages by itself asks first, since it does something the moment it is added.
  func add(_ template: GalleryTemplate, isConfirmed: Bool = false) {
    guard isConfirmed || !template.repeatsByItself else {
      isAdding = template
      return
    }
    window.perform(TemplateErrors.headline) { [workspace, window] in
      let added = try await TemplateGallery.add(template, to: workspace)
      if added.recurrence != nil { try await RecurringTemplates(workspace, language: .device).run() }
      let open = ShadowToastButton(LocalizedStringResource("Open", table: "Templates"), identifier: TemplatesAccessibilityID.toastOpen) {
        window.navigator.push(.template(added.id))
      }
      window.say(LocalizedStringResource("Added “\(added.name)” to your templates", table: "Templates"), systemImage: "checkmark", intent: .success, action: open)
    }
  }

  func duplicate(_ template: TemplateSummary) { TemplateActions(services: services, window: window).duplicate(template.id, named: template.name) }
  func delete(_ template: TemplateSummary) { TemplateActions(services: services, window: window).delete(template.id, named: template.name) }

  func move(_ template: TemplateID, _ step: ListOrder.Step, in ids: [TemplateID]) { reorder(template, ListOrder.moving(template, step, in: ids)) }

  func move(_ template: TemplateID, onto target: TemplateID, in ids: [TemplateID]) -> Bool {
    guard let moved = ListOrder.moving(template, onto: target, in: ids) else { return false }
    reorder(template, moved)
    return true
  }

  private func reorder(_ template: TemplateID, _ ids: [TemplateID]?) {
    guard let ids else { return }
    window.perform(TemplateErrors.headline) { [writes] in try await writes.move(template, after: ListOrder.predecessor(of: template, in: ids)) }
  }
}

/// What a card, a menu and the template's own screen all offer.
@MainActor
struct TemplateActions {
  let services: FolioServices
  let window: FolioWindowModel

  private var writes: TemplateWrites { TemplateWrites(services.workspace) }

  func duplicate(_ template: TemplateID, named name: String, opening: Bool = false) {
    window.perform(TemplateErrors.headline) { [services, writes, window] in
      await services.editors.flush()
      let copy = try await writes.duplicate(template, named: String(localized: "\(TemplateWords.name(name)) copy", table: "Templates"))
      if opening { window.navigator.push(.template(copy.id)) }
    }
  }

  func delete(_ template: TemplateID, named name: String, afterwards: @escaping @MainActor () -> Void = {}) {
    window.perform(TemplateErrors.headline) { [services, writes, window] in
      await services.editors.flush()
      try await writes.delete(template)
      afterwards()
      let undo = ShadowToastButton(LocalizedStringResource("Undo", table: "Templates"), identifier: TemplatesAccessibilityID.undo) {
        window.perform(TemplateErrors.headline) { try await writes.restore(template) }
      }
      window.say(LocalizedStringResource("Deleted “\(TemplateWords.name(name))”", table: "Templates"), systemImage: "trash", action: undo)
    }
  }
}

/// Pictures of the templates on screen. A card that comes back shows the last one at once and then asks for a new one, since the content may have been edited.
@MainActor
final class SketchCache {
  private let workspace: FolioWorkspace
  private var own: [PageID: TemplateSketch] = [:]
  private var gallery: [GalleryTemplate: TemplateSketch] = [:]

  init(workspace: FolioWorkspace) {
    self.workspace = workspace
  }

  subscript(root: PageID) -> TemplateSketch? { own[root] }
  subscript(template: GalleryTemplate) -> TemplateSketch? { gallery[template] }

  func load(_ root: PageID) async -> TemplateSketch? {
    let sketch = try? await workspace.read { reads in try TemplateSketch.load(root, in: reads) }
    if let sketch { own[root] = sketch }
    return own[root]
  }

  func load(_ template: GalleryTemplate) async -> TemplateSketch? {
    if let sketch = gallery[template] { return sketch }
    let sketch = await Self.sketch(of: template, on: workspace.moment().today)
    gallery[template] = sketch
    return sketch
  }

  @concurrent
  nonisolated private static func sketch(of template: GalleryTemplate, on day: CivilDate) async -> TemplateSketch? {
    TemplateSketch(TemplateGallery.content(of: template, on: day))
  }
}
