import FolioCore
import Foundation

/// What a text view reports, turned into the editor's commands. Links are followed by the view that shows them, since each window goes its own way.
extension PageEditorModel {
  /// Handed to every text view of the page.
  var textUndo: BlockTextUndo {
    BlockTextUndo(
      canUndo: { [weak self] in self?.canUndo ?? false }, canRedo: { [weak self] in self?.canRedo ?? false }, undo: { [weak self] in self?.undo() },
      redo: { [weak self] in self?.redo() })
  }

  func handle(_ event: BlockTextEvent, at place: TextPlace, in view: UUID) {
    switch event {
    // A text can lose the keyboard after another window has become the active one.
    case .blurred, .placed: break
    default: activate(view)
    }
    switch event {
    case .changed(let text, let old, let selection): type(text, over: old, at: place, selection: selection, typed: selection.isEmpty && text.length == old.length + 1)
    case .selected(let range): select(.text(TextSelection(place, range)), in: view, placing: false)
    case .composing(let isComposing): setComposing(isComposing)
    case .focused:
      setWriting(true, at: place, in: view)
      select(editor.selection.isText(at: place) ? editor.selection : .text(TextSelection(place, caret: 0)), in: view, placing: false)
    case .blurred: setWriting(false, at: place, in: view)
    case .placed(let token): caretPlaced(token, at: place)
    case .returned(let range): finishLine(at: place, range)
    case .backspaceAtStart: if case .text(let id) = place { mergeBackward(id, in: view) }
    case .deleteAtEnd: if case .text(let id) = place { perform { $0.mergeForward(id) } }
    case .tab(let backward): tab(at: place, backward: backward)
    case .escape: if trigger == nil { select(.blocks([place.block]), in: view) } else { dismissTrigger() }
    case .leaveUp(let x): leave(place, .above, in: view, at: .lastLine(x: x))
    case .leaveDown(let x): leave(place, .below, in: view, at: .firstLine(x: x))
    case .leaveBackward: leave(place, .previous, in: view)
    case .leaveForward: leave(place, .next, in: view)
    case .selectAll: selectAll()
    case .command(let command): run(command)
    case .restyle(let range, let change):
      select(.text(TextSelection(place, range)), in: view, placing: false)
      restyle(change)
    case .paste(let content, let range):
      select(.text(TextSelection(place, range)), in: view, placing: false)
      paste(content)
    case .slash(let id, _):
      if let command = SlashCommand.all.first(where: { $0.id == id }) { run(command) }
    case .mention(let target, let label, _): perform { $0.insertMention(target, label: label) }
    case .open: break
    }
  }

  func restyle(_ change: InlineStyleChange) {
    switch change {
    case .toggle(let mark): perform { $0.toggle(mark) }
    case .color(let color): perform { $0.setTextColor(color) }
    case .highlight(let color): perform { $0.setHighlight(color) }
    case .link(.url(let address)): perform { $0.setLink(address) }
    case .link(nil): perform { $0.setLink(nil) }
    case .link(let target?):
      guard case .text(let current) = editor.selection, let words = editor.tree.text(at: current.place)?.slice(current.range).plain, !words.isEmpty else { return }
      perform { $0.insertMention(target, label: words) }
    }
  }

  private func mergeBackward(_ id: BlockID, in view: UUID) {
    if !perform({ $0.mergeBackward(id) }), editor.firstBlock == id { leaveTop(in: view) }
  }

  private func finishLine(at place: TextPlace, _ range: Range<Int>) {
    switch place {
    case .text(let id): perform { $0.splitBlock(id, at: range) }
    case .caption, .cell: perform { $0.insertLineBreak(in: place, replacing: range) }
    }
  }

  private func tab(at place: TextPlace, backward: Bool) {
    switch place {
    case .text(let id): perform { backward ? $0.outdent([id]) : $0.indent([id]) }
    case .cell: perform { $0.moveToCell(backward ? .previous : .next) }
    case .caption: break
    }
  }

  /// The caret leaves a text upwards or downwards: to the cell beside it in a table, else to the block above or below.
  private func leave(_ place: TextPlace, _ direction: CellDirection, in view: UUID, at line: BlockTextFocus.Place? = nil) {
    let isBack = direction == .above || direction == .previous
    if case .cell(let row, _) = place {
      if let cell = editor.tree.cell(direction, of: place) {
        let end = editor.tree.text(at: cell)?.length ?? 0
        return select(.text(TextSelection(cell, caret: isBack ? end : 0)), in: view, at: line)
      }
      let table = editor.tree.parent(of: row) ?? row
      return leave(table, isBack: isBack, in: view, at: line)
    }
    leave(place.block, isBack: isBack, in: view, at: line)
  }

  private func leave(_ block: BlockID, isBack: Bool, in view: UUID, at line: BlockTextFocus.Place?) {
    if let target = isBack ? editor.focus(above: block) : editor.focus(below: block) {
      select(target, in: view, at: line)
    } else if isBack {
      leaveTop(in: view)
    }
  }
}

extension EditorSelection {
  func isText(at place: TextPlace) -> Bool {
    guard case .text(let current) = self else { return false }
    return current.place == place
  }
}
