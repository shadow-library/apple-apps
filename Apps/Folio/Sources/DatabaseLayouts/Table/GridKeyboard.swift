import FolioCore
import ShadowDesignSystem
import SwiftUI
import UniformTypeIdentifiers

/// The keyboard in a table: arrows and Tab move, Return edits, letters replace, Delete clears, and the usual commands copy and paste.
struct GridKeyboard: ViewModifier {
  let model: DatabaseModel
  let state: GridState
  @FocusState private var isFocused: Bool
  @Environment(\.layoutDirection) private var direction

  func body(content: Content) -> some View {
    content
      .focusable(interactions: .edit)
      .focused($isFocused)
      .focusEffectDisabled()
      .onKeyPress(phases: [.down, .repeat]) { press in handle(press) }
      // The second click of a double-click opens the cell, whose own field then takes the caret.
      .onChange(of: state.focusRequests) { if model.editing == nil { isFocused = true } }
      .onChange(of: model.editing) { old, new in if old != nil, new == nil { isFocused = true } }
      #if os(macOS)
        .onCopyCommand { provider(GridEdits(model, state).cells()) }
        .onCutCommand {
          let edits = GridEdits(model, state)
          let copied = provider(edits.cells())
          edits.clear()
          return copied
        }
        .onPasteCommand(of: [.utf8PlainText, .plainText]) { _ in GridEdits(model, state).paste() }
      #endif
  }

  #if os(macOS)
    private func provider(_ cells: [[GridCell]]?) -> [NSItemProvider] {
      guard let cells else { return [] }
      return [NSItemProvider(object: DatabaseClipboard.text(for: cells) as NSString)]
    }
  #endif

  private func handle(_ press: KeyPress) -> KeyPress.Result {
    guard isFocused, model.editing == nil else { return .ignored }
    let edits = GridEdits(model, state)
    let (isCommand, isShift) = (press.modifiers.contains(.command), press.modifiers.contains(.shift))
    guard let place = state.selection?.anchor else {
      guard GridStep.arrows.contains(press.key), let first = state.map.first else { return .ignored }
      state.select(first, reveals: true)
      return .handled
    }
    if let step = GridStep(press.key, isCommand: isCommand, isReversed: direction == .rightToLeft, page: page) {
      guard press.modifiers.isDisjoint(with: [.control, .option]) else { return .ignored }
      let from = isShift ? state.selection?.head ?? place : place
      if let next = state.map.moved(from, rows: step.rows, columns: step.columns) { state.select(next, extending: isShift, reveals: true) }
      return .handled
    }
    switch press.key {
    case .tab, GridKey.backTab:
      // At either end the key goes on to what comes after the table.
      guard let next = state.map.next(place, by: isShift || press.key == GridKey.backTab ? -1 : 1) else { return .ignored }
      state.select(next, reveals: true)
    case .return: if isCommand { model.open(place.row) } else { start(place) }
    case .space where isFlag(place): edits.toggle(place)
    case .escape:
      if !model.selection.isEmpty { model.selection = [] } else if state.block?.isSingle == false { state.select(place) } else { state.select(nil) }
    case _ where GridKey.isDelete(press.key): if isCommand { model.trash(rows) } else { edits.clear() }
    case "a" where isCommand: selectAll()
    #if os(iOS)
      case "c" where isCommand: edits.copy()
      case "x" where isCommand: edits.cut()
      case "v" where isCommand: edits.paste()
    #endif
    default:
      guard let typed = GridKey.typed(press), !isFlag(place), press.phase == .down else { return .ignored }
      state.edit(place, model, typed: typed)
    }
    return .handled
  }

  private var page: Int { max(Int(state.scroll.place.viewport.height / max(state.rowHeight, 1)) - 3, 1) }

  private var rows: [PageID] { state.block.map(state.map.rows) ?? [] }

  private func isFlag(_ place: CellPlace) -> Bool { model.snapshot?.field(place.field).map { $0.shape == .flag && $0.isEditable } ?? false }

  private func start(_ place: CellPlace) { if isFlag(place) { GridEdits(model, state).toggle(place) } else { state.edit(place, model) } }

  private func selectAll() {
    let map = state.map
    guard let first = map.first, let last = map.cell(row: map.places.count - 1, column: map.fields.count - 1) else { return }
    state.select(from: first, to: last)
  }
}

/// How far a key moves in a table. Steps beyond an edge stop at it, which is how Command goes all the way.
nonisolated struct GridStep: Equatable {
  var rows = 0
  var columns = 0

  static let arrows: Set<KeyEquivalent> = [.upArrow, .downArrow, .leftArrow, .rightArrow]
  /// More than any table has.
  private static let far = 1_000_000

  init?(_ key: KeyEquivalent, isCommand: Bool, isReversed: Bool, page: Int) {
    let one = isCommand ? Self.far : 1
    switch key {
    case .upArrow: rows = -one
    case .downArrow: rows = one
    case .leftArrow: columns = isReversed ? one : -one
    case .rightArrow: columns = isReversed ? -one : one
    case .pageUp: rows = -page
    case .pageDown: rows = page
    case .home: if isCommand { rows = -Self.far } else { columns = -Self.far }
    case .end: if isCommand { rows = Self.far } else { columns = Self.far }
    default: return nil
    }
  }
}
