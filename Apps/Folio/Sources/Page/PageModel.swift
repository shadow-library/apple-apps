import FolioCore
import Foundation
import Observation
import ShadowAppShell

nonisolated struct PageContents: Equatable {
  let header: PageHeader
  /// The name of the template the page is the content of.
  let template: String?
}

/// One page in one window: what its header shows, its editor, and what the owner is doing around the text.
@MainActor
@Observable
final class PageModel {
  let page: PageID
  /// This view among all that show the page.
  let view = UUID()
  let title: PageField
  let summary: PageField
  let find: FindModel
  let commands = EditorCommands()
  let contents = ReadObserver<PageContents?>()
  private(set) var editor: PageEditorModel?
  /// The first line on screen, which the outline follows.
  private(set) var topLine: BlockID?
  /// Counts the attempts to read the page after a failure.
  private(set) var attempts = 0

  @ObservationIgnored let services: FolioServices
  @ObservationIgnored let window: FolioWindowModel
  @ObservationIgnored weak var undoManager: UndoManager? {
    didSet {
      title.undoManager = undoManager
      summary.undoManager = undoManager
    }
  }
  /// Whether the page was scrolled to where it was left, which happens once.
  @ObservationIgnored private var hasArrived = false

  init(page: PageID, services: FolioServices, window: FolioWindowModel) {
    self.page = page
    self.services = services
    self.window = window
    let writes = PageWrites(services.workspace)
    title = PageField(LocalizedStringResource("Rename", table: "Page"), window: window) { try await writes.rename(page, to: $0) }
    summary = PageField(LocalizedStringResource("Change Summary", table: "Page"), window: window) { try await writes.setSummary($0, of: page) }
    find = FindModel(view: view)
  }

  var writes: PageWrites { PageWrites(services.workspace) }
  var navigator: FolioNavigator { window.navigator }

  // Following the page

  func follow() async {
    await contents.run {
      services.workspace.observe(PageHeader.kinds) { [page] reads in
        guard let header = try PageHeader.load(page, in: reads) else { return nil }
        var template: String?
        if case .template(let id) = header.standing { template = try reads.template(id)?.name }
        return PageContents(header: header, template: template)
      }
    } onValue: { found in
      guard let header = found?.header else { return }
      title.hear(header.page.title)
      summary.hear(header.page.summary)
      editor?.setEditable(header.isEditable)
    }
  }

  func tryAgain() { attempts += 1 }

  /// Keeps the page's text open for as long as the calling task runs.
  func openText(isEditable: Bool) async {
    // An editor that was let go of while another page covered this one is made anew.
    let editor = services.editors.model(for: page)
    editor.setEditable(isEditable)
    self.editor = editor
    await services.editors.show(page)
  }

  func noteOpened() async { try? await RecentPages(services.workspace).noteOpened(page) }

  /// The view goes: what was typed is saved, and the page remembers where it was.
  func leave() {
    find.close()
    title.endEditing()
    summary.endEditing()
    rememberPlace()
  }

  /// Saves everything typed on the page, before something works on it as it is stored.
  func flush() async {
    await title.flush()
    await summary.flush()
    await services.editors.flush(page)
  }

  // The place in the page

  func shows(_ lines: [BlockID]) {
    let shown = Set(lines)
    let top = editor?.rows.first { shown.contains($0.id) }?.id
    if top != topLine { topLine = top }
  }

  /// The line to scroll to when the text is first there: what a link or a search named, else where the page was left.
  func arrive() -> BlockID? {
    defer { hasArrived = true }
    if let named = takeFocus() { return named }
    guard !hasArrived, let editor, let last = PagePlaces(in: services.defaults).block(on: page) else { return nil }
    return editor.line(of: last)
  }

  /// The line of the block a link or a search named, which is marked.
  func takeFocus() -> BlockID? {
    guard let editor, editor.phase == .ready, let block = navigator.takeFocus(on: page), let line = editor.reveal(block) else { return nil }
    editor.select(.blocks([block]), in: view)
    return line
  }

  private func rememberPlace() {
    guard let editor, editor.phase == .ready, hasArrived else { return }
    var places = PagePlaces(in: services.defaults)
    let old = places
    places.leave(page, at: topLine == editor.rows.first?.id ? nil : topLine)
    if places != old { places.save(in: services.defaults) }
  }

  // The caret

  /// Takes the caret from the title to the first line.
  func enterText() {
    guard let editor, editor.phase == .ready, editor.isEditable else { return }
    editor.activate(view)
    guard let first = editor.editor.firstBlock else { return enterEnd() }
    let isText = editor.editor.tree[first]?.type.known?.hasText ?? false
    editor.select(isText ? .caret(first, 0) : .blocks([first]), in: view)
  }

  func enterEnd() {
    guard let editor else { return }
    editor.activate(view)
    editor.perform { $0.focusEnd() }
  }

  /// The caret goes to a field above the text: nothing in the text stays selected for the menus to act on.
  func leaveText() {
    guard let editor, editor.activeView == view, editor.selection != .none else { return }
    editor.select(.none, in: view)
  }

  // Changes, each one step to undo

  func setIcon(_ icon: PageIcon?) {
    guard let old = contents.value?.header.page.icon ?? nil, old != icon else {
      if contents.value?.header.page.icon == nil, icon != nil { change(LocalizedStringResource("Change Icon", table: "Page"), from: nil, to: icon, setIcon) }
      return
    }
    change(LocalizedStringResource("Change Icon", table: "Page"), from: old, to: icon, setIcon)
  }
}
