import FolioCore
import Foundation
import Observation
import ShadowAppShell
import ShadowSync

/// What the page has to ask the owner before it can go on with a command.
nonisolated enum EditorRequest: Hashable, Identifiable {
  /// Something from outside the page for the place of the caret: a picture, a page, a date.
  case need(SlashCommand.Need)
  case template

  var id: Self { self }
}

/// The caret left the text upwards at its very top, for the title above it in the view that had it.
nonisolated struct TopExit: Hashable {
  let view: UUID
  let token: Int
}

/// The editor of one open page, shared by every window that shows it. It turns what the text views and menus report into the core's commands, publishes only what
/// changed, and saves by itself.
@MainActor
@Observable
final class PageEditorModel {
  enum Phase: Equatable {
    case loading, ready, gone
    case failed(PresentedError)
  }

  enum SaveState: Equatable {
    case saved, saving
    case failed(PresentedError)
  }

  let page: PageID
  private(set) var phase = Phase.loading
  private(set) var saveState = SaveState.saved
  /// The lines of the page in reading order, those inside something folded left out.
  private(set) var rows: [BlockRow] = []
  /// Counts every change but typing. What is worked out from the tree on demand reads it: the blocks of a column, a table's grid, the outline.
  private(set) var structure = 0
  /// Counts every change, typing too.
  private(set) var revision = 0
  private(set) var selection = EditorSelection.none
  private(set) var folded: Set<BlockID> = []
  private(set) var canUndo = false
  private(set) var canRedo = false
  private(set) var trigger: TypingTrigger?
  private(set) var isEditable = true
  /// The page view with the caret.
  private(set) var activeView: UUID?
  private(set) var topExit: TopExit?
  var request: EditorRequest?

  /// Changed only through `perform` and the methods beside it, which publish. Reading it observes nothing.
  @ObservationIgnored private(set) var editor: EditorState
  @ObservationIgnored let workspace: FolioWorkspace
  @ObservationIgnored private let saver: EditorSaver
  @ObservationIgnored private let folds: FoldStore
  @ObservationIgnored private let versions: VersionWrites
  @ObservationIgnored private let unsaved: UnsavedWork
  @ObservationIgnored private var models: [BlockID: BlockModel] = [:]
  /// What find in page marks, for each view that looks for something.
  @ObservationIgnored private var found: [UUID: [BlockID: [TextPlace: BlockTextMatches]]] = [:]
  @ObservationIgnored private var clock = AutosaveClock()
  @ObservationIgnored private var timer: Task<Void, Never>?
  @ObservationIgnored private var saving: Task<Void, Never>?
  @ObservationIgnored private var following: Task<Void, Never>?
  @ObservationIgnored private var unsavedToken: UUID?
  @ObservationIgnored private var caretHolder: BlockID?
  @ObservationIgnored private var tokens = 0
  @ObservationIgnored private var isComposing = false
  @ObservationIgnored private var held: StoredBlocks?
  /// Whether `editor` holds the page. From then on it is never read anew, which would drop what is not saved.
  @ObservationIgnored private var isOpen = false

  init(page: PageID, workspace: FolioWorkspace, fetch: @escaping @Sendable (BlobID) async throws -> URL, unsaved: UnsavedWork = .shared) {
    self.page = page
    self.workspace = workspace
    self.unsaved = unsaved
    saver = EditorSaver(workspace)
    folds = FoldStore(workspace)
    versions = VersionWrites(workspace, fetch: fetch)
    editor = EditorState(BlockTree(page, []))
  }

  /// The model of a block for the view that draws it; nil once the block is gone.
  func block(_ id: BlockID) -> BlockModel? {
    if let model = models[id] { return model }
    guard let block = editor.tree[id] else { return nil }
    let model = BlockModel(block, isSelected: isSelected(id))
    for (view, blocks) in found { model.mark(blocks[id] ?? [:], in: view) }
    models[id] = model
    return model
  }

  /// The lines inside one column, as `rows` for the page.
  func rows(in column: BlockID) -> [BlockRow] {
    _ = structure
    return editor.tree.rows(in: column, folded: editor.folded)
  }

  /// Runs a command that changes the page. False when it was refused, with nothing changed.
  @discardableResult
  func perform(_ command: (inout EditorState) -> EditorSelection?) -> Bool {
    guard isEditable, phase == .ready, command(&editor) != nil else { return false }
    publish()
    placeCaret()
    edited()
    return true
  }

  /// Text as the owner left it in a text view. `typed` is true for one character from the keyboard, which can complete a shortcut.
  func type(_ text: RichText, at place: TextPlace, selection range: Range<Int>, typed: Bool) {
    guard isEditable, phase == .ready else { return }
    editor.setText(text, of: place, selection: range, at: .now)
    if typed, editor.applyShortcut() != nil {
      publish()
      placeCaret()
    } else {
      if let block = editor.tree[place.block] { models[place.block]?.show(block) }
      publishSelection()
    }
    edited()
  }

  /// Follows a selection the owner made. With `placing`, the text views are told as well.
  func select(_ target: EditorSelection, in view: UUID? = nil, placing: Bool = true, at place: BlockTextFocus.Place? = nil) {
    if let view { activeView = view }
    let fitted = editor.select(target)
    let folds = editor.folded
    if folds == folded { publishSelection() } else { publish() }
    if placing || fitted != target { placeCaret(place) }
  }

  /// Everything in the caret's text first, then every block.
  func selectAll() { extend { $0.selectAll() } }

  /// Every block between two, for Shift with a click or an arrow.
  func selectBlocks(from first: BlockID, to last: BlockID) { extend { $0.selectBlocks(from: first, to: last) } }

  func setFolded(_ isFolded: Bool, _ id: BlockID) {
    editor.setFolded(isFolded, id)
    publish()
  }

  /// The window whose menus and drops act on the page next.
  func activate(_ view: UUID) { activeView = view }

  func leaveTop(in view: UUID) {
    tokens += 1
    topExit = TopExit(view: view, token: tokens)
  }

  /// The line of `rows` that shows a block once nothing is folded around it: a table for its cells, a row of columns for what is in them.
  func line(of id: BlockID) -> BlockID? {
    let tree = editor.tree
    guard tree.contains(id) else { return nil }
    return tree.ancestors(of: id).last { ancestor in [.table, .columns].contains(tree[ancestor]?.type.known) } ?? id
  }

  /// Opens what is folded around a block and returns its line.
  @discardableResult
  func reveal(_ id: BlockID) -> BlockID? {
    let hiding = editor.tree.ancestors(of: id).filter(editor.folded.contains)
    if !hiding.isEmpty {
      for ancestor in hiding { editor.setFolded(false, ancestor) }
      publish()
    }
    return line(of: id)
  }

  /// Marks what a view found in the texts of the page, in place of what it marked before.
  func mark(_ matches: [FindInPage.Match], current: FindInPage.Match?, in view: UUID) {
    var marked = [BlockID: [TextPlace: BlockTextMatches]]()
    for match in matches {
      marked[match.block, default: [:]][match.place, default: BlockTextMatches()].ranges.append(match.range)
      if match == current { marked[match.block]?[match.place]?.current = match.range }
    }
    let old = found.updateValue(marked, forKey: view) ?? [:]
    if marked.isEmpty { found[view] = nil }
    for id in Set(old.keys).union(marked.keys) where old[id] != marked[id] { models[id]?.mark(marked[id] ?? [:], in: view) }
  }

  func dismissTrigger() {
    editor.dismissTrigger()
    trigger = editor.trigger
  }

  func undo() { perform { $0.undo() } }
  func redo() { perform { $0.redo() } }

  /// A text view that is composing characters keeps what other devices write out of its page until it is done.
  func setComposing(_ composing: Bool) {
    isComposing = composing
    guard !composing, let stored = held else { return }
    held = nil
    adopt(stored)
  }

  /// A page that becomes locked keeps what was typed before.
  func setEditable(_ editable: Bool) {
    guard editable != isEditable else { return }
    isEditable = editable
    if !editable { Task { await flush() } }
  }

  /// Reads the page and follows it until `stop`. Calling it again after a failure tries again.
  func start() {
    guard following == nil else { return }
    if case .failed = phase { phase = .loading }
    following = Task { await follow() }
  }

  func stop() {
    following?.cancel()
    following = nil
  }

  /// Saves everything, however long that takes; what could not be saved stays in the editor and `saveState` says so. Call it before anything that works on the
  /// stored page.
  func flush() async {
    timer?.cancel()
    await saving?.value
    while save() {
      await saving?.value
      if case .failed = saveState { return }
    }
  }

  /// Saves, and keeps a version of a page that changed.
  func close() async {
    await flush()
    _ = try? await versions.snapshotIfNeeded(page)
  }

  func saveNow() {
    timer?.cancel()
    save()
  }

  private func follow() async {
    while !Task.isCancelled {
      do {
        if !isOpen {
          editor = try await saver.open(page)
          isOpen = true
          phase = .ready
          publish()
        }
        for try await stored in saver.changes(of: page) {
          if isComposing { held = stored } else { adopt(stored) }
        }
        return
      } catch let error as FolioError where error.reason == .absent {
        phase = .gone
        return
      } catch {
        if Task.isCancelled { return }
        guard isOpen else {
          phase = .failed(FolioErrors.presented(error))
          following = nil
          return
        }
        try? await Task.sleep(for: .seconds(2))
      }
    }
  }

  private func extend(_ select: (inout EditorState) -> EditorSelection?) {
    guard select(&editor) != nil else { return }
    publishSelection()
    placeCaret()
  }

  private func adopt(_ stored: StoredBlocks) {
    let caret = editor.selection
    guard editor.rebase(onto: stored) else { return }
    publish()
    if editor.selection != caret { placeCaret() }
    if !editor.isDirty { settled() }
  }

  private func edited() {
    revision += 1
    clock.edited(isDirty: editor.isDirty, at: .now)
    guard editor.isDirty else { return settled() }
    if unsavedToken == nil { unsavedToken = unsaved.register { [weak self] in await self?.flush() } }
    schedule()
  }

  private func settled() {
    clock.edited(isDirty: false, at: .now)
    timer?.cancel()
    if let unsavedToken { unsaved.unregister(unsavedToken) }
    unsavedToken = nil
  }

  private func schedule() {
    timer?.cancel()
    guard let deadline = clock.deadline, !editor.isSaving else { return }
    timer = Task { [weak self] in
      try? await Task.sleep(for: .seconds(max(deadline.timeIntervalSinceNow, 0)))
      if !Task.isCancelled { self?.save() }
    }
  }

  /// False when there is nothing to save, or a save is running.
  @discardableResult
  private func save() -> Bool {
    guard let commit = editor.beginCommit() else { return false }
    saveState = .saving
    saving = Task { await write(commit) }
    return true
  }

  private func write(_ commit: PendingCommit) async {
    let shown = editor.tree
    do {
      // What is stored is still the page from before this edit, which is what an automatic version is for.
      _ = try? await versions.snapshotIfNeeded(page)
      let receipt = try await saver.save(commit)
      editor.committed(receipt)
      clock.saved(isDirty: editor.isDirty, at: .now)
      saveState = .saved
      if !editor.isDirty { settled() }
    } catch {
      editor.commitFailed()
      clock.failed(at: .now)
      saveState = .failed(FolioErrors.presented(error))
    }
    // Only what another device wrote meanwhile changes the page here; what was typed since is on screen already.
    if editor.tree != shown { publish() }
    schedule()
  }

  private func publish() {
    let shown = editor.rows
    if shown != rows { rows = shown }
    for (id, model) in models {
      if let block = editor.tree[id] { model.show(block) } else { models[id] = nil }
    }
    structure += 1
    revision += 1
    if editor.folded != folded {
      folded = editor.folded
      Task { [folds, folded, page] in try? await folds.save(folded, on: page) }
    }
    publishSelection()
  }

  private func publishSelection() {
    let (old, new) = (selection, editor.selection)
    if new != old {
      selection = new
      if case .blocks(let ids) = old { for id in ids { models[id]?.setSelected(false) } }
    }
    if case .blocks(let ids) = new { for id in ids { models[id]?.setSelected(true) } }
    if editor.trigger != trigger { trigger = editor.trigger }
    if editor.canUndo != canUndo { canUndo = editor.canUndo }
    if editor.canRedo != canRedo { canRedo = editor.canRedo }
  }

  private func isSelected(_ id: BlockID) -> Bool {
    guard case .blocks(let ids) = editor.selection else { return false }
    return ids.contains(id)
  }

  /// Done once, or a line that is scrolled away and made anew would take the caret again.
  func caretPlaced(_ token: Int, at place: TextPlace) {
    guard let model = models[place.block], model.caret?.focus.token == token else { return }
    model.ask(nil)
  }

  /// Lets the text with the caret ask in a dialog of its own, beside the words.
  func ask(_ dialog: BlockTextDialog) {
    guard isEditable, case .text(let current) = editor.selection else { return }
    placeCaret(.dialog(dialog, current.range))
  }

  private func placeCaret(_ place: BlockTextFocus.Place? = nil) {
    let holder: BlockID? = if case .text(let current) = editor.selection { current.place.block } else { nil }
    if let caretHolder, caretHolder != holder { models[caretHolder]?.ask(nil) }
    caretHolder = holder
    guard case .text(let current) = editor.selection else { return }
    tokens += 1
    let focus = BlockTextFocus(place: place ?? .range(current.range), token: tokens, typing: current.isCaret ? editor.typingStyle : nil)
    block(current.place.block)?.ask(CaretRequest(place: current.place, focus: focus, view: activeView))
  }
}
