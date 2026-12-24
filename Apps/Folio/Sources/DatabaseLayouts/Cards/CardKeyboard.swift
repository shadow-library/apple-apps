import FolioCore
import SwiftUI

/// The keyboard over a layout of cards: arrows walk through them, Return opens, Space selects, and Command with Delete puts them in the trash.
struct CardKeyboard: ViewModifier {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot
  let map: CardMap
  /// Which way a list runs: down a board's column, or across a gallery's line.
  let axis: Axis
  @Binding var cursor: RowPlace?
  /// Whether Option with an arrow moves the card itself.
  var moves = false
  let reveal: (RowPlace) -> Void
  @FocusState private var isFocused: Bool
  @Environment(\.layoutDirection) private var direction

  func body(content: Content) -> some View {
    content
      .focusable(interactions: .edit)
      .focused($isFocused)
      .focusEffectDisabled()
      .onKeyPress(phases: [.down, .repeat]) { press in handle(press) }
      .onChange(of: cursor) { if cursor != nil, model.editing == nil { isFocused = true } }
      .onChange(of: model.editing) { old, new in
        if let old, new == nil {
          cursor = RowPlace(row: old.row, group: old.group)
          isFocused = true
        }
      }
  }

  private func handle(_ press: KeyPress) -> KeyPress.Result {
    guard isFocused, model.editing == nil else { return .ignored }
    let actions = LayoutActions(model)
    switch press.key {
    case .upArrow, .downArrow, .leftArrow, .rightArrow:
      if press.modifiers.contains(.option), moves, let cursor { return carry(cursor, press.key) }
      guard press.modifiers.isDisjoint(with: [.command, .option, .control]) else { return .ignored }
      return move(press.key)
    case .return:
      guard let cursor else { return .ignored }
      if press.modifiers.contains(.option) { model.editing = CellPlace(row: cursor.row, field: .title, group: cursor.group) } else { model.open(cursor.row) }
    case .space:
      guard let cursor else { return .ignored }
      actions.toggle(cursor.row)
    case .escape:
      guard cursor != nil || !model.selection.isEmpty else { return .ignored }
      if model.selection.isEmpty { cursor = nil } else { model.selection = [] }
    case _ where GridKey.isDelete(press.key):
      guard press.modifiers.contains(.command), let cursor else { return .ignored }
      model.trash(actions.affected(by: cursor.row, snapshot))
    default: return .ignored
    }
    return .handled
  }

  private func step(_ key: KeyEquivalent) -> (isAlong: Bool, step: Int) {
    let isForward = key == .downArrow || key == (direction == .rightToLeft ? .leftArrow : .rightArrow)
    return ((axis == .vertical) == (key == .upArrow || key == .downArrow), isForward ? 1 : -1)
  }

  /// Moves the card within its column, or to the next one.
  private func carry(_ place: RowPlace, _ key: KeyEquivalent) -> KeyPress.Result {
    let actions = LayoutActions(model)
    let (isAlong, step) = step(key)
    if isAlong {
      let siblings = RowSiblings(snapshot, group: place.group)
      guard actions.canArrange, let spot = step < 0 ? siblings.up([place.row]) : siblings.down([place.row]) else { return .handled }
      model.move([place.row], to: spot)
    } else if let group = place.group, actions.canChangeGroup(snapshot), let next = neighbor(of: group, by: step) {
      model.move([place.row], from: group, to: next)
      cursor = RowPlace(row: place.row, group: next)
    }
    return .handled
  }

  private func neighbor(of group: RowGroup.Key, by step: Int) -> RowGroup.Key? {
    let shown = snapshot.groups.filter { !$0.isHidden }.map(\.key)
    guard let index = shown.firstIndex(of: group), shown.indices.contains(index + step) else { return nil }
    return shown[index + step]
  }

  private func move(_ key: KeyEquivalent) -> KeyPress.Result {
    let (isAlong, step) = step(key)
    guard let place = cursor else {
      guard let first = map.first else { return .ignored }
      cursor = first
      reveal(first)
      return .handled
    }
    guard let next = isAlong ? map.along(place, by: step) : map.across(place, by: step) else { return .handled }
    cursor = next
    reveal(next)
    return .handled
  }
}
