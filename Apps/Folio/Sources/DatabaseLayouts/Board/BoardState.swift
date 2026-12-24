import FolioCore
import Observation
import ShadowDesignSystem
import SwiftUI

/// A column of a board: how far down it is scrolled, and where its cards are.
@MainActor
final class BoardColumnState {
  let scroll = ScrollDriver()
  let frames = ItemFrames<PageID>()
  /// Where the cards begin in the board's viewport.
  var top: CGFloat = 0
}

/// A board on screen: where it is scrolled to, which cards the keyboard is on, and what is being dragged over it.
@MainActor
@Observable
final class BoardState {
  nonisolated static let space = "folio-board"
  nonisolated static let viewport = "folio-board-viewport"
  nonisolated static let cards = "folio-board-cards"

  let scroll = ScrollDriver()
  let previews = CardPreviews()
  @ObservationIgnored let frames = ItemFrames<RowGroup.Key>()
  @ObservationIgnored private var columns: [RowGroup.Key: BoardColumnState] = [:]

  var cursor: RowPlace?
  /// Empty columns the owner wants to see whole.
  var opened: Set<RowGroup.Key> = []
  private(set) var insertion: BoardInsertion?
  /// Where the line for a dragged column stands in the board's content.
  private(set) var columnLine: CGFloat?
  @ObservationIgnored private var columnSpot: ListSpot<OptionID>?

  func column(_ key: RowGroup.Key) -> BoardColumnState {
    if let column = columns[key] { return column }
    let column = BoardColumnState()
    columns[key] = column
    return column
  }

  func reveal(_ place: RowPlace, in group: RowGroup.Key) {
    if let frame = frames[group] { scroll.reveal(CGRect(x: scroll.leading(of: frame), y: 0, width: frame.width, height: 1)) } else { scroll.position.scrollTo(id: group) }
    let column = column(group)
    if let frame = column.frames[place.row] {
      column.scroll.reveal(CGRect(x: 0, y: frame.minY - Spacing.space2, width: 1, height: frame.height + 2 * Spacing.space2))
    } else {
      column.scroll.position.scrollTo(id: place, anchor: .center)
    }
  }

  /// Follows a drag at a point of the viewport and says whether it can be dropped there.
  func drag(at point: CGPoint, _ model: DatabaseModel, _ snapshot: DatabaseSnapshot) -> Bool {
    if let group = LayoutDrag.shared.group(in: model.database) { return dragColumn(group, at: point) }
    guard let (_, source) = LayoutDrag.shared.rows(in: model.database) else { return false }
    let actions = LayoutActions(model)
    let update = { @MainActor [self] in
      let new = place(at: point, source, actions, snapshot)
      if new != insertion { insertion = new }
    }
    update()
    scroll.follow(point, .horizontal, update)
    for (key, column) in columns where key != insertion?.group { column.scroll.stop() }
    if let insertion {
      let column = column(insertion.group)
      column.scroll.follow(CGPoint(x: 0, y: point.y - column.top), .vertical, update)
    }
    return insertion != nil
  }

  private func place(at point: CGPoint, _ source: RowGroup.Key?, _ actions: LayoutActions, _ snapshot: DatabaseSnapshot) -> BoardInsertion? {
    let x = scroll.frame(at: point).x
    guard let group = frames.frames.min(by: { BoardOrder.distance($0.value, x) < BoardOrder.distance($1.value, x) })?.key else { return nil }
    guard group == source || snapshot.groups.isEmpty || actions.canChangeGroup(snapshot) else { return nil }
    let column = column(group)
    let y = column.scroll.place.offset.y + point.y - column.top
    let insertion = BoardInsertion(group, at: y, in: column.frames.ordered.map { ($0.id, $0.frame) }, arranges: actions.canArrange, spacing: Spacing.space2)
    return group == source && !actions.canArrange ? nil : insertion
  }

  private func dragColumn(_ group: RowGroup.Key, at point: CGPoint) -> Bool {
    guard case .option(let option) = group else { return false }
    let update = { @MainActor [self] in
      let found = BoardOrder.spot(for: option, at: scroll.frame(at: point).x, in: frames.frames, isReversed: scroll.axis.isReversed)
      columnSpot = found?.spot
      if found?.line != columnLine { columnLine = found?.line }
    }
    update()
    scroll.follow(point, .horizontal, update)
    return true
  }

  func stopDragging() {
    scroll.stop()
    for column in columns.values { column.scroll.stop() }
    if insertion != nil { insertion = nil }
    if columnLine != nil { columnLine = nil }
    columnSpot = nil
  }

  func drop(_ model: DatabaseModel, _ snapshot: DatabaseSnapshot) -> Bool {
    let actions = LayoutActions(model)
    if let group = LayoutDrag.shared.group(in: model.database) {
      guard let option = actions.option(of: group), let columnSpot else { return false }
      actions.moveOption(option, to: columnSpot)
      return true
    }
    guard let insertion, let (rows, source) = LayoutDrag.shared.rows(in: model.database) else { return false }
    actions.drop(rows, from: source, to: snapshot.groups.isEmpty ? nil : insertion.group, at: insertion.spot)
    return true
  }
}
