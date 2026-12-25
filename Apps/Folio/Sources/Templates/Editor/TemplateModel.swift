import FolioCore
import Foundation
import Observation
import ShadowAppShell
import ShadowDesignSystem

/// One template on its own screen: its content, its setup, and a preview with sample answers.
@MainActor
@Observable
final class TemplateModel {
  enum Mode: Hashable {
    case content, setup, preview
  }

  let id: TemplateID
  @ObservationIgnored let services: FolioServices
  @ObservationIgnored let window: FolioWindowModel
  let observer = ReadObserver<Standing>()
  var mode = Mode.content
  var showsPanel = true
  var samples = AnswerDraft()
  /// A template that has no name yet asks for one first, once.
  @ObservationIgnored private var asksForName = false
  private(set) var context: TemplateContext
  private(set) var databases: [PageSummary] = []
  private(set) var uses: [PageSummary] = []
  var attempt = 0
  private var form = InFlight<[FormField]>()
  private var rule = InFlight<RecurrenceRule?>()
  @ObservationIgnored private var hasArrived = false

  static let kinds: Set<FolioKind> = [.template, .page, .block, .cell, .property, .option, .view]

  init(id: TemplateID, services: FolioServices, window: FolioWindowModel) {
    self.id = id
    self.services = services
    self.window = window
    context = TemplateContext(at: services.workspace.moment(), language: .device)
  }

  private var workspace: FolioWorkspace { services.workspace }
  private var writes: TemplateWrites { TemplateWrites(workspace) }
  private var actions: TemplateActions { TemplateActions(services: services, window: window) }

  struct Observing: Hashable {
    let day: CivilDate
    let attempt: Int
  }

  var observing: Observing { Observing(day: services.day.today, attempt: attempt) }
  var today: CivilDate { services.day.today }

  func observe() async {
    let (id, today) = (id, services.day.today)
    await observer.run {
      workspace.observe(Self.kinds) { reads in try Standing.load(id, on: today, in: reads) }
    } onValue: { standing in
      form.arrived()
      rule.arrived()
      if case .shown(let shown) = standing { arrived(shown) }
    }
  }

  private func arrived(_ shown: Shown) {
    context = TemplateContext(at: workspace.moment(), language: .device, parentTitle: shown.destination?.title ?? "")
    if shown.template.variant == .block { context.pageTitle = String(localized: "Page title", table: "Templates") }
    samples.given = SampleAnswers.refreshing(samples.given, for: shown.template.form, named: TemplateWords.name(shown.template.name), in: context)
    guard !hasArrived else { return }
    hasArrived = true
    asksForName = shown.template.name.isEmpty
    if asksForName { mode = .setup }
  }

  func takeNameRequest() -> Bool {
    defer { asksForName = false }
    return asksForName
  }

  // What the setup shows: the stored template with what is on its way to the store.
  func questions(_ template: TemplateRecord) -> [FormField] { form.value ?? template.form }
  func recurrence(_ template: TemplateRecord) -> RecurrenceRule? { rule.value ?? template.recurrence }

  private func perform(_ work: @escaping @MainActor (TemplateWrites) async throws -> Void) {
    window.perform(TemplateErrors.headline) { [writes] in try await work(writes) }
  }

  func name(_ template: TemplateRecord) -> SavedText { field(template.name) { [writes, id] in try await writes.rename(id, to: $0) } }
  func summary(_ template: TemplateRecord) -> SavedText { field(template.summary) { [writes, id] in try await writes.setSummary($0, of: id) } }

  private func field(_ stored: String, _ write: @escaping @MainActor (String) async throws -> Void) -> SavedText {
    SavedText(stored, write: write) { [window] error in window.failure = FolioErrors.presented(error, headline: TemplateErrors.headline) }
  }

  func setIcon(_ icon: PageIcon?) { perform { [id] in try await $0.setIcon(icon, of: id) } }
  func setDatabase(_ database: PageID?) { perform { [id] in try await $0.setDatabase(database, of: id) } }
  func setUsual(_ isUsual: Bool, of database: PageID) { perform { [id] in try await $0.setDefault(isUsual ? id : nil, forRowsOf: database) } }

  func setForm(_ fields: [FormField], afterwards: @escaping @MainActor () -> Void = {}) {
    form.begin(fields)
    perform { [self] writes in
      do {
        try await writes.setForm(fields, of: id)
        form.end(isRefused: false)
      } catch {
        form.end(isRefused: true)
        throw error
      }
      afterwards()
    }
  }

  func deleteQuestion(_ key: String, of template: TemplateRecord) {
    var fields = questions(template)
    guard let index = fields.firstIndex(where: { $0.key == key }) else { return }
    let field = fields.remove(at: index)
    setForm(fields) { [self] in
      let undo = ShadowToastButton(LocalizedStringResource("Undo", table: "Templates"), identifier: TemplatesAccessibilityID.undo) { [self] in putBack(field, at: index) }
      let name = field.label.isEmpty ? VariableText.words(field.key) : field.label
      window.say(LocalizedStringResource("Deleted “\(name)”", table: "Templates"), systemImage: "trash", action: undo)
    }
  }

  /// Into the questions as they are by then.
  private func putBack(_ field: FormField, at index: Int) {
    window.perform(TemplateErrors.headline) { [self] in
      guard var fields = try await workspace.read({ [id] reads in try reads.template(id)?.form }) else { throw FolioError.absent(id.ref) }
      fields.insert(field, at: min(index, fields.count))
      setForm(fields)
    }
  }

  func setRecurrence(_ recurrence: RecurrenceRule?) {
    rule.begin(recurrence)
    perform { [self] writes in
      do {
        try await writes.setRecurrence(recurrence, of: id)
        rule.end(isRefused: false)
      } catch {
        rule.end(isRefused: true)
        throw error
      }
    }
  }

  /// Nil repeats no more. What else the rule says stays, and one of a newer version gives way to whatever is chosen, also to what this version reads it as.
  func setFrequency(_ frequency: RecurrenceFrequency?, of template: TemplateRecord) {
    let present = recurrence(template)
    guard let frequency else {
      if present != nil { setRecurrence(nil) }
      return
    }
    guard present?.frequency != frequency || present?.unknownFrequency != nil else { return }
    var changed = present ?? RecurrenceRule(frequency, start: today)
    changed.setFrequency(frequency)
    setRecurrence(changed)
  }

  func setDestination(_ place: PageContainer) { perform { [id] in try await $0.setDestination(place.parent, of: id) } }

  /// Makes the page of a day that is already due, which happens by itself only when the app comes to the front.
  func makeDuePage(_ template: TemplateRecord) {
    window.perform(TemplateErrors.headline) { [id, services, window] in
      await services.editors.flush(template.root)
      let outcome = try await RecurringTemplates(services.workspace, language: .device).run()
      if let failed = outcome.failed.first(where: { $0.template == id }) { throw failed.error }
      if let made = outcome.made.first(where: { $0.template == id }) { window.navigator.push(.page(made.page)) }
    }
  }

  func setCondition(_ condition: TemplateCondition?, of section: TemplateSection) {
    window.perform(TemplateErrors.headline) { [services] in
      await services.editors.flush(section.page)
      try await TemplateBlocks(services.workspace).setCondition(condition, of: section.id, on: section.page)
    }
  }

  func addSection(_ condition: TemplateCondition?, to root: PageID) {
    window.perform(TemplateErrors.headline) { [services, window] in
      await services.editors.flush(root)
      _ = try await TemplateBlocks(services.workspace).addSection(condition, to: root)
      window.say(LocalizedStringResource("Added a section at the end of the content", table: "Templates"), systemImage: "checkmark", intent: .success)
    }
  }

  /// Goes to a section where it stands, which may be a page inside the template's own.
  func show(_ section: TemplateSection, of template: TemplateRecord) {
    guard section.page == template.root else { return window.navigator.push(.page(section.page), focus: section.id) }
    mode = .content
    window.navigator.point(to: section.id, on: section.page)
  }

  func remove(_ section: TemplateSection) {
    window.perform(TemplateErrors.headline) { [services] in
      await services.editors.flush(section.page)
      try await TemplateBlocks(services.workspace).remove([section.id], from: section.page)
    }
  }

  func duplicate(_ template: TemplateRecord) { actions.duplicate(id, of: template.root, named: template.name, opening: true) }

  func delete(_ template: TemplateRecord) {
    actions.delete(id, of: template.root, named: template.name) { [window, id] in Self.leave(id, window.navigator) }
  }

  /// Takes the template's screen off the stack, unless the owner has gone somewhere else meanwhile.
  private static func leave(_ id: TemplateID, _ navigator: FolioNavigator) {
    guard navigator.place == .template(id) else { return }
    if navigator.layout == .tabs {
      _ = navigator.paths[navigator.tab]?.popLast()
    } else if navigator.path.popLast() == nil {
      navigator.open(.templates)
    }
  }

  func restore() { perform { [id] in try await $0.restore(id) } }

  func loadDatabases() async {
    let loaded = try? await workspace.read { reads in
      let tree = try SidebarTree.load(in: reads)
      var found = [PageSummary]()
      var stack = Array(tree.roots.reversed())
      while let page = stack.popLast() {
        if page.variant == .database { found.append(page) }
        stack += tree.children(of: page.id).reversed()
      }
      return found
    }
    databases = loaded ?? []
  }

  func loadUses() async { uses = (try? await actions.uses(of: id)) ?? [] }

  func copy(_ variable: String) {
    Clipboard.copy(variable)
    window.say(LocalizedStringResource("Copied \(variable)", table: "Templates"), systemImage: "doc.on.doc")
  }
}
