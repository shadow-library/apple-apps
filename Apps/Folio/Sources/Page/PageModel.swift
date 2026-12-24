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
  /// Whether the title was scrolled away, so that the bar shows it.
  private(set) var isTitleAway = false
  /// Where the title ends, from the top of the page.
  @ObservationIgnored var titleEnd: CGFloat = 0
  /// The first line on screen, which the outline follows.
  private(set) var topLine: BlockID?
  @ObservationIgnored private var shown: Set<BlockID> = []
  /// Counts the attempts to read the page after a failure.
  private(set) var attempts = 0
  /// The cover's place while the owner moves its picture.
  var coverPlace: Int?
  var isChoosingCoverPhoto = false
  var isChoosingCoverFile = false
  /// Counts the times a menu asked for the summary's field.
  private(set) var summaryRequests = 0
  /// Asks the title to take the caret; the title takes the request away once it did.
  var titleRequest: TitleRequest?
  /// The heading the owner chose in the outline.
  private(set) var chosenHeading: ChosenHeading?

  @ObservationIgnored let services: FolioServices
  @ObservationIgnored let window: FolioWindowModel
  @ObservationIgnored weak var undoManager: UndoManager? {
    didSet {
      title.undoManager = undoManager
      summary.undoManager = undoManager
    }
  }
  /// The editor whose text was scrolled to where the page was left, which happens once for each.
  @ObservationIgnored private weak var arrived: PageEditorModel?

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

  enum TitleRequest {
    case all, end
  }

  struct ChosenHeading: Equatable {
    let block: BlockID
    let count: Int
  }

  // Following the page

  func follow() async {
    services.editors.setFields(of: page, in: view) { [weak self] in await self?.flushFields() }
    defer { services.editors.setFields(of: page, in: view, nil) }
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
      editor?.record = header.page
      editor?.setEditable(header.isEditable)
    }
  }

  /// Another device can have deleted the page without having seen what was done to it. Then it is made anew, and this window goes on with that one.
  func goOnWithSuccessor() async {
    do {
      for try await found in services.workspace.observe([.page], { [page] reads in try reads.successor(of: page) }) {
        guard let found else { continue }
        navigator.replace(page, with: found)
        window.say(LocalizedStringResource("Another device deleted this page. It’s back because it had changed.", table: "Page"), systemImage: "arrow.uturn.backward")
        return
      }
    } catch { return }
  }

  func tryAgain() { attempts += 1 }
  func askForSummary() { summaryRequests += 1 }

  /// Keeps the page's text open for as long as the calling task runs.
  func openText(isEditable: Bool) async {
    // An editor that was let go of while another page covered this one is made anew.
    let editor = services.editors.model(for: page)
    editor.record = contents.state.value??.header.page ?? editor.record
    editor.setEditable(isEditable)
    self.editor = editor
    await services.editors.show(page)
  }

  func noteOpened() async { try? await RecentPages(services.workspace).noteOpened(page) }

  /// The view goes: what was typed is saved, and the page remembers where it was.
  func leave() {
    find.close(selectsMatch: false)
    title.endEditing()
    summary.endEditing()
    // Undo acts on what is on screen, and a page that has gone is no target for it.
    for target in [self, title, summary] as [AnyObject] { undoManager?.removeAllActions(withTarget: target) }
    rememberPlace()
    editor?.forget(view)
  }

  private func flushFields() async {
    await title.flush()
    await summary.flush()
  }

  // The place in the page

  func shows(_ lines: [BlockID]) {
    shown = Set(lines)
    let top = editor?.rows.first { shown.contains($0.id) }?.id
    if top != topLine { topLine = top }
  }

  /// The line to scroll to when the text is first there: what a link or a search named, else where the page was left.
  func arrive() -> BlockID? {
    let isNew = arrived !== editor
    arrived = editor
    if let named = takeFocus() { return named }
    guard isNew, let editor, let last = PagePlaces(in: services.defaults).block(on: page) else { return nil }
    return editor.line(of: last)
  }

  /// The line of the block a link or a search named, which is marked.
  func takeFocus() -> BlockID? {
    guard let editor, editor.phase == .ready, let block = navigator.takeFocus(on: page), let line = editor.reveal(block) else { return nil }
    editor.select(.blocks([block]), in: view)
    return line
  }

  func scrolled(to offset: CGFloat) {
    let isAway = titleEnd > 0 && offset > titleEnd
    if isAway != isTitleAway { isTitleAway = isAway }
  }

  func show(heading: BlockID) { chosenHeading = ChosenHeading(block: heading, count: (chosenHeading?.count ?? 0) + 1) }

  func rememberPlace() {
    guard let editor, editor.phase == .ready, arrived === editor else { return }
    var places = PagePlaces(in: services.defaults)
    let old = places
    places.leave(page, at: topLine == editor.rows.first?.id ? nil : topLine)
    if places != old { places.save(in: services.defaults) }
  }

  // The caret

  func isShown(_ line: BlockID) -> Bool { shown.contains(line) }

  struct CaretLine {
    let line: BlockID
    /// How far down it the caret is, from 0 to 1, when the line is a high one.
    let depth: Double?
    /// Whether the whole line can be brought on screen for its caret.
    let isShort: Bool
  }

  /// The line with this view's caret.
  var caret: CaretLine? {
    guard let editor, editor.activeView == view, case .text(let caret) = editor.editor.selection, let line = editor.line(of: caret.place.block) else { return nil }
    let depth = CaretFollower.depth(of: caret.place, at: caret.range.upperBound, on: line, in: editor.editor.tree)
    return CaretLine(line: line, depth: depth, isShort: depth == nil && line == caret.place.block)
  }

  /// Nothing was written yet.
  var isBlank: Bool {
    guard let editor, editor.phase == .ready else { return false }
    let tree = editor.editor.tree
    return tree.count < 2 && tree.roots.allSatisfy { tree[$0]?.type == .known(.paragraph) && tree[$0]?.text.isEmpty == true }
  }

  var canEnterText: Bool { editor?.phase == .ready && editor?.isEditable == true }

  /// Takes the caret from the title to the first line.
  func enterText() {
    guard let editor, canEnterText else { return }
    editor.activate(view)
    guard let first = editor.editor.firstBlock else { return enterEnd() }
    let isText = editor.editor.tree[first]?.type.known?.hasText ?? false
    editor.select(isText ? .caret(first, 0) : .blocks([first]), in: view)
  }

  func enterEnd() {
    guard let editor else { return }
    editor.activate(view)
    editor.perform(caret: .enters) { $0.focusEnd() }
  }

  /// The caret goes to a field above the text: nothing in the text stays selected for the menus to act on.
  func leaveText() {
    guard let editor, editor.activeView == view, editor.selection != .none else { return }
    editor.select(.none, in: view)
  }
}
