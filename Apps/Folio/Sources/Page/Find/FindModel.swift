import FolioCore
import Foundation
import Observation

/// Find and replace on the page in one view. It looks away from the main actor, a moment after the words or the page changed.
@MainActor
@Observable
final class FindModel {
  private(set) var isShown = false
  var text = "" { didSet { if text != oldValue { look(after: Self.typingPause, movesOn: true) } } }
  var replacement = ""
  var options = FindInPage.Options() { didSet { if options != oldValue { look(after: .zero, movesOn: true) } } }
  private(set) var result: FindInPage?
  private(set) var current: FindInPage.Match?
  /// Counts the times the field should take the caret.
  private(set) var focusRequests = 0
  /// Counts the times the page should show the match the owner is at.
  private(set) var reveals = 0

  @ObservationIgnored private let view: UUID
  private var editor: PageEditorModel?
  @ObservationIgnored private var looking: Task<Void, Never>?
  /// Where the search goes on from: the caret when it began, then the last match.
  @ObservationIgnored private var origin: (block: BlockID, offset: Int)?

  init(view: UUID) {
    self.view = view
  }

  var count: Int { result?.matches.count ?? 0 }
  /// From 1 on; nil while no match is chosen.
  var position: Int? { current.flatMap { result?.index(of: $0) }.map { $0 + 1 } }
  var isEditable: Bool { editor?.isEditable == true }
  var canReplace: Bool { isEditable && current?.isReplaceable == true }
  var canReplaceAll: Bool { isEditable && result?.matches.contains(where: \.isReplaceable) == true }

  func show(on editor: PageEditorModel) {
    self.editor = editor
    focusRequests += 1
    if case .text(let selection) = editor.editor.selection {
      origin = (selection.place.block, selection.range.lowerBound)
      let words = editor.editor.focusedText?.slice(selection.range).plain ?? ""
      if !words.isEmpty, words.count <= Self.longestWords, !words.contains(where: \.isNewline) { text = words }
    } else {
      origin = editor.editor.selection.blockIDs.first.map { ($0, 0) }
    }
    guard !isShown else { return }
    isShown = true
    look(after: .zero, movesOn: true)
  }

  /// Leaves the caret on the match the owner is at, unless the page goes with it.
  func close(selectsMatch: Bool = true) {
    guard isShown else { return }
    let found = current
    looking?.cancel()
    isShown = false
    result = nil
    current = nil
    editor?.mark([], current: nil, in: view)
    if selectsMatch, let found { editor?.select(.text(TextSelection(found.place, found.range)), in: view) }
    editor = nil
  }

  /// The page has changed: the matches are looked for again, and the owner stays where they are.
  func pageChanged() { if isShown { look(after: Self.typingPause, movesOn: false) } }

  func next() { step { $0.next(after: $1) } }
  func previous() { step { $0.previous(before: $1) } }

  func replace() {
    guard let editor, canReplace, let result, let current else { return }
    let changed = result.replacing(current, with: replacement, in: editor.editor.tree)
    guard apply(changed, to: editor) else { return }
    origin = (current.block, current.range.lowerBound + replacement.utf16.count)
    show(FindInPage(text, options: options, in: editor.editor.tree), movesOn: true)
  }

  /// Returns how many were replaced, all of them one step to undo.
  func replaceAll() -> Int {
    guard let editor, canReplaceAll, let result else { return 0 }
    let (changed, count) = result.replacingAll(with: replacement, in: editor.editor.tree)
    guard apply(changed, to: editor) else { return 0 }
    show(FindInPage(text, options: options, in: editor.editor.tree), movesOn: false)
    return count
  }

  /// One step of this view, whichever had the caret last.
  private func apply(_ changed: BlockTree, to editor: PageEditorModel) -> Bool {
    editor.activate(view)
    return editor.perform(caret: .stays) { $0.apply(changed) }
  }

  private func step(_ move: (FindInPage, FindInPage.Match?) -> FindInPage.Match?) {
    guard isShown, let result else { return }
    // Return right after typing asks for the first match of the new words, not for the next of the old ones.
    guard result.text == text, result.options == options else { return look(after: .zero, movesOn: true) }
    current = move(result, current)
    settle()
    reveals += 1
  }

  private func look(after pause: Duration, movesOn: Bool) {
    guard isShown, let editor else { return }
    looking?.cancel()
    looking = Task { [text, options] in
      if pause > .zero { try? await Task.sleep(for: pause) }
      if Task.isCancelled { return }
      let found = await Self.find(text, options, in: editor.editor.tree)
      if !Task.isCancelled { show(found, movesOn: movesOn) }
    }
  }

  private func show(_ found: FindInPage, movesOn: Bool) {
    looking?.cancel()
    result = found
    let old = current
    if let old, !movesOn, found.index(of: old) != nil {
      current = old
    } else {
      current = origin.flatMap { found.first(from: $0.block, offset: $0.offset) } ?? found.matches.first
    }
    settle()
    if movesOn, current != nil { reveals += 1 }
  }

  private func settle() {
    if let current { origin = (current.block, current.range.lowerBound) }
    editor?.mark(result?.matches ?? [], current: current, in: view)
  }

  @concurrent
  private nonisolated static func find(_ text: String, _ options: FindInPage.Options, in tree: BlockTree) async -> FindInPage {
    FindInPage(text, options: options, in: tree)
  }

  private static let typingPause = Duration.milliseconds(180)
  private static let longestWords = 200
}
