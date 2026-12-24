import FolioCore
import ShadowDesignSystem
import SwiftUI

struct DatabaseBoardLayout: View {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot
  @State private var state = BoardState()
  @ScaledMetric(relativeTo: .body) private var textScale: CGFloat = 1

  var body: some View {
    let board = BoardLayout(snapshot)
    Group {
      if LayoutActions(model).hiding(snapshot) != nil || board.columns.isEmpty && board.hidden.isEmpty {
        LayoutEmptyState(model: model, snapshot: snapshot)
      } else {
        GeometryReader { proxy in BoardView(model: model, state: state, snapshot: snapshot, board: board, viewport: proxy.size, scale: min(textScale, 1.4)) }
      }
    }
    .modifier(LayoutExtent(style: model.style, height: naturalHeight(board)))
    .modifier(LayoutUpkeep(model: model, snapshot: snapshot))
    .task(id: state.previews.wanted) { await state.previews.observe(model.services.workspace) }
  }

  /// As high as the longest column, for cards of the usual height.
  private func naturalHeight(_ board: BoardLayout) -> CGFloat {
    let cards = CGFloat(board.columns.map(\.rows.count).max() ?? 0)
    let picture = snapshot.view.options.preview == .none ? 0 : CardSizes.picture(snapshot.view.options.cardSize)
    return 120 + cards * (72 + picture) * textScale
  }
}

private struct BoardView: View {
  let model: DatabaseModel
  let state: BoardState
  let snapshot: DatabaseSnapshot
  let board: BoardLayout
  let viewport: CGSize
  let scale: CGFloat
  @Environment(\.horizontalSizeClass) private var sizeClass
  @Environment(\.layoutDirection) private var direction

  var body: some View {
    let isNarrow = sizeClass == .compact || viewport.width < 480
    let fit = BoardFit(
      board.columns, size: snapshot.view.options.cardSize, viewport: viewport.width, isNarrow: isNarrow, scale: scale, spacing: Spacing.space3, opened: state.opened)
    scroller(fit)
      .modifier(BoardSnapping(isOn: isNarrow))
      .coordinateSpace(.named(BoardState.viewport))
      .modifier(CardKeyboard(model: model, snapshot: snapshot, map: map, axis: .vertical, cursor: cursor, moves: true) { reveal($0) })
      .onDrop(
        of: [.folioRows],
        delegate: LayoutDrop(
          accepts: { LayoutDrag.shared.rows(in: model.database) != nil || LayoutDrag.shared.group(in: model.database) != nil },
          moved: { state.drag(at: $0, model, snapshot) }, left: { state.stopDragging() }, dropped: { _ in state.drop(model, snapshot) })
      )
      .onChange(of: shownEdit, initial: true) { _, place in if let place { reveal(place) } }
  }

  private func scroller(_ fit: BoardFit) -> some View {
    ScrollView(.horizontal) {
      LazyHStack(alignment: .top, spacing: fit.spacing) {
        ForEach(board.columns) { column in
          Group {
            if fit.collapsed.contains(column.key) {
              BoardStrip(column: column, model: model, state: state, snapshot: snapshot)
            } else {
              BoardColumn(column: column, group: group(column.key), columns: board.columns.map(\.key), model: model, state: state, snapshot: snapshot, scale: scale)
            }
          }
          .frame(width: fit.width(of: column.key), height: max(viewport.height - 2 * Spacing.space3, 0), alignment: .top)
          .reportsFrame(of: column.key, to: state.frames, in: BoardState.space)
        }
        if !board.hidden.isEmpty {
          BoardHiddenColumns(columns: board.hidden, model: model, snapshot: snapshot).frame(
            width: min(fit.width, 240), height: max(viewport.height - 2 * Spacing.space3, 0), alignment: .top)
        }
      }
      .scrollTargetLayout()
      .padding(Spacing.space3)
      .coordinateSpace(.named(BoardState.space))
      .overlay { if let line = state.columnLine { DropLine(frame: CGRect(x: line - 1, y: 0, width: 2, height: viewport.height)) } }
    }
    .driven(by: state.scroll, direction)
  }

  /// Cards know their group only where the view has groups.
  private func group(_ key: RowGroup.Key) -> RowGroup.Key? { snapshot.groups.isEmpty ? nil : key }

  private var map: CardMap { CardMap(board.columns.map { column in column.rows.map { RowPlace(row: $0.id, group: group(column.key)) } }) }

  private var cursor: Binding<RowPlace?> {
    Binding {
      state.cursor
    } set: {
      state.cursor = $0
    }
  }

  private func reveal(_ place: RowPlace) { if let key = place.group ?? board.columns.first?.key { state.reveal(place, in: key) } }

  private var shownEdit: RowPlace? {
    guard let place = model.editing, snapshot.rows.contains(where: { $0.id == place.row }) else { return nil }
    return RowPlace(row: place.row, group: place.group)
  }
}

/// One column to a swipe on a phone.
private struct BoardSnapping: ViewModifier {
  let isOn: Bool

  func body(content: Content) -> some View { if isOn { content.scrollTargetBehavior(.viewAligned) } else { content } }
}

nonisolated enum CardSizes {
  static func picture(_ size: CardSize) -> CGFloat {
    switch size {
    case .small: 96
    case .medium: 140
    case .large: 200
    }
  }

  /// How narrow a card of a gallery gets before a line holds one less.
  static func least(_ size: CardSize) -> CGFloat {
    switch size {
    case .small: 150
    case .medium: 220
    case .large: 320
    }
  }
}
