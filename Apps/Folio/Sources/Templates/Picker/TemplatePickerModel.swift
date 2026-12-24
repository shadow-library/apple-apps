import FolioCore
import Foundation
import Observation
import ShadowAppShell
import ShadowDesignSystem

/// Choosing a template, answering what it asks, and making the page or the blocks.
@MainActor
@Observable
final class TemplatePickerModel {
  nonisolated struct Library: Equatable, Sendable {
    var own: [TemplateEntry] = []
    var rows: [TemplateEntry] = []
    /// What a new row of the database starts from, chosen beforehand.
    var usual: TemplateID?
  }

  /// Where the result goes, by name, with what a template can read of it.
  nonisolated struct Destination: Equatable, Sendable {
    var name: String?
    var parentTitle = ""
    /// The title of the page that blocks go into; empty for one without a title yet, which takes the template's.
    var pageTitle: String?
  }

  let target: TemplateTarget
  @ObservationIgnored let services: FolioServices
  @ObservationIgnored let window: FolioWindowModel
  let library = ReadObserver<Library>()

  var search = ""
  private(set) var chosen: TemplateChoice?
  private(set) var content: TemplateContent?
  private(set) var destination = Destination()
  private(set) var context: TemplateContext
  var draft = AnswerDraft()
  var title = ""
  /// What the page would be called if no title is typed.
  var suggestedTitle = ""
  var place: PageContainer
  /// For a reusable block: shown in place and changed everywhere at once, instead of copied.
  var isSynced = false
  private(set) var isWorking = false
  private(set) var failure: PresentedError?
  private(set) var attempt = 0
  /// Counts the tries that stopped at a question, so that each one brings that question into sight.
  private(set) var refusals = 0
  @ObservationIgnored private var recent: [TemplateID]
  @ObservationIgnored private var hasOffered = false
  /// What was answered for the templates looked at before, for when one is chosen again.
  @ObservationIgnored private var drafts: [TemplateChoice: (AnswerDraft, String)] = [:]

  init(target: TemplateTarget, chosen: TemplateChoice?, services: FolioServices, window: FolioWindowModel) {
    self.target = target
    self.chosen = chosen
    self.services = services
    self.window = window
    place = target.container ?? .workspace
    context = TemplateContext(at: services.workspace.moment(), language: .device)
    recent = RecentTemplates.load(from: services.defaults)
  }

  private var workspace: FolioWorkspace { services.workspace }
  private var runner: TemplateRunner { TemplateRunner(workspace, language: context.language) }

  var makesPage: Bool { target.container != nil }
  /// A row stays in the database it was asked for.
  var canChoosePlace: Bool { target.container?.isDatabase == false }

  var sections: [TemplateEntrySection] {
    let library = library.state.value ?? Library()
    return TemplateCatalog.sections(for: target, own: library.own, rows: library.rows, recent: recent, search: search)
  }

  var entry: TemplateEntry? {
    guard let chosen else { return nil }
    switch chosen {
    case .gallery(let template): return TemplateEntry(template)
    case .own:
      let library = library.state.value ?? Library()
      return (library.own + library.rows).first { $0.choice == chosen }
    }
  }

  var form: [FormField] { content?.template.form ?? [] }

  /// A question named title is the title, and blocks give one only to a page that has none.
  var offersTitle: Bool {
    guard let entry, !startsRepeating, !form.contains(where: { FormKey.normalized($0.key) == FormKey.title }) else { return false }
    return makesPage || (entry.variant == .page && destination.pageTitle?.isEmpty == true)
  }

  /// A built-in template that makes its pages by itself is not filled in: it is added, and its first page opens.
  var startsRepeating: Bool { if case .gallery(let template) = chosen { template.repeatsByItself } else { false } }
  var canSync: Bool { !makesPage && entry?.variant == .block }

  var answers: FormAnswers {
    var answers = draft.given
    if offersTitle, !title.allSatisfy(\.isWhitespace) { answers[FormKey.title] = .text(title) }
    return answers
  }

  var problems: [FormProblem] { TemplateForm.problems(with: answers, for: form, in: context) }

  /// The context a preview is drawn in: blocks read the title of the page they go into, unless it takes the template's.
  var previewContext: TemplateContext {
    var context = context
    if let pageTitle = destination.pageTitle, !pageTitle.isEmpty || entry?.variant == .block { context.pageTitle = pageTitle }
    return context
  }

  func observe() async {
    let database: PageID? = if case .database(let id) = target.container { id } else { nil }
    await library.run {
      workspace.observe([.template, .page]) { reads in
        var library = Library(own: try TemplateList.load(in: reads).templates.compactMap(TemplateEntry.init))
        if let database {
          let rows = try RowTemplates.load(for: database, in: reads)
          library.rows = rows.templates.compactMap(TemplateEntry.init)
          library.usual = rows.defaultTemplate
        }
        return library
      }
    } onValue: { library in
      guard !hasOffered else { return }
      hasOffered = true
      if chosen == nil, let usual = library.usual { choose(.own(usual)) }
    }
  }

  func choose(_ choice: TemplateChoice?) {
    guard choice != chosen else { return }
    if let chosen { drafts[chosen] = (draft, title) }
    chosen = choice
    content = nil
    (draft, title) = choice.flatMap { drafts[$0] } ?? (AnswerDraft(), "")
    suggestedTitle = ""
    isSynced = false
    failure = nil
  }

  struct Loading: Hashable {
    let chosen: TemplateChoice?
    let place: PageContainer
    let attempt: Int
  }

  var loading: Loading { Loading(chosen: chosen, place: place, attempt: attempt) }

  func tryAgain() { attempt += 1 }

  /// Loads what the choice makes and what its variables mean in the place it goes to.
  func load() async {
    do {
      let target = target
      let place = place
      destination = try await workspace.read { reads in try Self.destination(of: target, place, reads) }
      context = TemplateContext(at: workspace.moment(), language: .device, parentTitle: destination.parentTitle)
      guard let chosen else { return }
      if content == nil {
        // The last words written into the template belong to it, although they may not be stored yet.
        if case .own(let id) = chosen, let root = try await workspace.read({ reads in try reads.template(id)?.root }) { await services.editors.flush(root) }
        let loaded = try await Self.content(of: chosen, on: context.day, in: workspace)
        guard chosen == self.chosen else { return }
        content = loaded
      }
      failure = nil
    } catch {
      show(error)
    }
  }

  nonisolated private static func destination(of target: TemplateTarget, _ place: PageContainer, _ reads: IndexReads) throws -> Destination {
    switch target {
    case .newPage, .newRow:
      let title = try place.parent.flatMap { try reads.page($0)?.title }
      return Destination(name: title.map(TemplateWords.pageTitle), parentTitle: title ?? "")
    case .blocks(let id, _):
      guard let page = try reads.page(id) else { return Destination(pageTitle: "") }
      let parent = try page.place.container.parent.flatMap { try reads.page($0)?.title }
      return Destination(name: TemplateWords.pageTitle(page.title), parentTitle: parent ?? "", pageTitle: page.title)
    }
  }

  @concurrent
  nonisolated private static func content(of choice: TemplateChoice, on day: CivilDate, in workspace: FolioWorkspace) async throws -> TemplateContent {
    switch choice {
    case .own(let id): try await workspace.read { reads in try TemplateContent.load(id, in: reads) }
    case .gallery(let template): TemplateGallery.content(of: template, on: day)
    }
  }

  private func show(_ error: any Error) {
    guard !(error is CancellationError) else { return }
    failure = FolioErrors.presented(error, headline: TemplateErrors.headline)
  }

  /// Makes what was chosen and goes there. False leaves the sheet open with what is wrong.
  func create() async -> Bool {
    guard !isWorking, let chosen, content != nil else { return false }
    guard startsRepeating || isSynced || problems.isEmpty else {
      draft.showsMissing = true
      refusals += 1
      return false
    }
    isWorking = true
    failure = nil
    defer { isWorking = false }
    do {
      switch target {
      case .newPage, .newRow: try await makePage(chosen)
      case .blocks(let page, let block): try await insert(chosen, into: page, after: block)
      }
      return true
    } catch {
      show(error)
      return false
    }
  }

  private func makePage(_ choice: TemplateChoice) async throws {
    // Adding a built-in template makes the added one the choice, whose title is asked for only once it is read.
    let answers = answers
    let template = try await own(choice)
    if startsRepeating {
      let outcome = try await RecurringTemplates(workspace, language: context.language).run()
      let made = outcome.made.first { $0.template == template }?.page
      window.navigator.push(made.map { .page($0) } ?? .template(template))
      return
    }
    let page =
      if case .newRow(let database, let place) = target {
        try await place.make(template, answers: answers, in: database, runner, DatabaseWrites(workspace))
      } else {
        try await runner.create(template, answers: answers, in: place)
      }
    window.navigator.push(.page(page))
  }

  private func insert(_ choice: TemplateChoice, into page: PageID, after block: BlockID?) async throws {
    let (entry, answers) = (entry, answers)
    await services.editors.flush(page)
    let template = try await own(choice)
    let inserted =
      if isSynced {
        [try await SyncedBlocks(workspace).insert(template, into: page, after: block)]
      } else {
        try await runner.insert(template, answers: answers, into: page, after: block)
      }
    window.navigator.push(.page(page), focus: inserted.first)
    // The blocks of a page template may bring a title, an icon and pages along, which taking the blocks out again would leave behind.
    guard let entry, entry.variant == .block, !inserted.isEmpty else { return }
    offerUndo(of: inserted, on: page, named: entry.name)
  }

  private func offerUndo(of blocks: [BlockID], on page: PageID, named name: String) {
    let undo = ShadowToastButton(LocalizedStringResource("Undo", table: "Templates"), identifier: TemplatesAccessibilityID.undo) { [services, window] in
      window.perform(TemplateErrors.headline) {
        await services.editors.flush(page)
        try await TemplateBlocks(services.workspace).remove(blocks, from: page)
      }
    }
    window.say(LocalizedStringResource("Inserted “\(TemplateWords.name(name))”", table: "Templates"), systemImage: "square.on.square", action: undo)
  }

  /// The owner's template to use, a built-in one once it was added to theirs. One that was added stays chosen, so that a second try does not add it again.
  private func own(_ choice: TemplateChoice) async throws -> TemplateID {
    let id: TemplateID
    switch choice {
    case .own(let own): id = own
    case .gallery(let template):
      id = try await TemplateGallery.add(template, to: workspace).id
      if !template.repeatsByItself { chosen = .own(id) }
    }
    RecentTemplates.add(id, to: services.defaults)
    return id
  }
}
