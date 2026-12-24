import FolioCore
import ShadowDesignSystem
import SwiftUI

struct DatabaseTableLayout: View {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot
  @State private var state = GridState()
  @ScaledMetric(relativeTo: .body) private var textScale: CGFloat = 1

  var body: some View {
    GeometryReader { proxy in GridView(model: model, state: state, snapshot: snapshot, viewport: proxy.size, height: height, scale: min(textScale, 1.6)) }
      .modifier(LayoutExtent(style: model.style, height: naturalHeight))
      .modifier(LayoutUpkeep(model: model, snapshot: snapshot, folds: state.folds))
      .overlay(alignment: .bottom) {
        if state.isPasting {
          ShadowLoading(Text("Pasting…", tableName: "DatabaseLayouts"), extent: .inline).padding(Spacing.space3).shadowGlass(in: .capsule).padding(.bottom, height + Spacing.space3)
        }
      }
  }

  private var height: CGFloat { ShadowDensity.current == .touch ? max(ShadowMetrics.rowTouch, ShadowMetrics.rowTouch * textScale) : 32 }

  /// The rows with the headings, the calculations and a line for each group and for adding to it.
  private var naturalHeight: CGFloat {
    guard !snapshot.rows.isEmpty || !snapshot.groups.isEmpty else { return LayoutExtent.most }
    let folded = state.folds.folded(snapshot.groups)
    let lines = snapshot.groups.isEmpty ? snapshot.rows.count + 1 : snapshot.groups.reduce(0) { $0 + (folded.contains($1.key) ? 1 : $1.rows.count + 2) }
    return CGFloat(lines + 2) * height
  }
}

/// The grid in the space it has. The scroll view is a view of its own, so that scrolling draws nothing but itself.
private struct GridView: View {
  let model: DatabaseModel
  let state: GridState
  let snapshot: DatabaseSnapshot
  let viewport: CGSize
  let height: CGFloat
  let scale: CGFloat
  @Environment(\.horizontalSizeClass) private var sizeClass
  @Environment(\.accessibilityVoiceOverEnabled) private var speaks

  var body: some View {
    let columns = columns
    let folded = state.folds.folded(snapshot.groups)
    let content = GridContent(
      model: model, state: state, snapshot: snapshot, map: state.map(snapshot, folded), folded: folded, columns: columns, viewport: viewport, height: height, scale: scale)
    GridScroller(state: state, content: content, drawsAll: speaks)
      .modifier(GridKeyboard(model: model, state: state))
      .onDrop(
        of: [.folioRows],
        delegate: LayoutDrop(
          accepts: { LayoutDrag.shared.rows(in: model.database) != nil }, moved: { state.dragRows(at: $0, model, snapshot) }, left: { state.stopDraggingRows() },
          dropped: { _ in state.dropRows(model) })
      )
      .onChange(of: columns, initial: true) {
        state.columns = columns
        state.rowHeight = height
        state.scrolled(state.scroll.place, drawsAll: speaks)
      }
      .onChange(of: speaks) { state.scrolled(state.scroll.place, drawsAll: speaks) }
      .onChange(of: snapshot.columns.map(\.width)) { state.widths = [:] }
      .onChange(of: shownEdit, initial: true) { _, place in
        guard let place, state.selection?.anchor != place else { return }
        state.select(place, reveals: true)
      }
      .onChange(of: editedColumn) { _, field in if let field { state.reveal(field) } }
  }

  private var columns: GridColumns {
    let isTouch = ShadowDensity.current == .touch
    let gutter: CGFloat = isTouch ? (model.selection.isEmpty ? 0 : ShadowMetrics.tapTarget) : 44
    return GridColumns(
      snapshot.columns, widths: state.widths, scale: scale, viewport: viewport.width, share: sizeClass == .compact ? 0.5 : 0.6, gutter: gutter,
      trailing: model.isLocked ? 0 : ShadowMetrics.tapTarget)
  }

  /// The column whose settings are open once it has arrived, as after adding a property.
  private var editedColumn: FieldKey? { state.editedProperty.flatMap { property in snapshot.columns.first { $0.key == .property(property) }?.key } }

  /// The cell being edited once it is on screen. An edit that starts elsewhere, as with a new row, brings the table to it.
  private var shownEdit: CellPlace? { model.editing.flatMap { state.map.position(of: $0) == nil ? nil : $0 } }
}

private struct GridScroller: View {
  let state: GridState
  let content: GridContent
  let drawsAll: Bool
  @Environment(\.layoutDirection) private var direction

  var body: some View {
    ScrollView([.horizontal, .vertical]) { content }
      .defaultScrollAnchor(.topLeading)
      .driven(by: state.scroll, direction) { state.scrolled($0, drawsAll: drawsAll) }
      .scrollDismissesKeyboard(.interactively)
  }
}

private struct GridContent: View {
  let model: DatabaseModel
  let state: GridState
  let snapshot: DatabaseSnapshot
  let map: GridMap
  let folded: Set<RowGroup.Key>
  let columns: GridColumns
  let viewport: CGSize
  let height: CGFloat
  let scale: CGFloat
  @Environment(\.layoutDirection) private var direction

  var body: some View {
    LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders, .sectionFooters]) {
      Section {
        if isEmpty {
          LayoutEmptyState(model: model, snapshot: snapshot)
            .frame(width: viewport.width, height: max(viewport.height - 2 * height, 0))
            .pinnedToLeadingEdge(direction)
        } else {
          ForEach(map.items) { item in line(item).reportsFrame(of: item.id, to: state.frames, in: GridState.space) }
        }
      } header: {
        GridHeader(model: model, state: state, columns: columns, height: height, scale: scale)
      } footer: {
        if !isEmpty {
          GridCalculations(calculations: snapshot.calculations, model: model, state: state, columns: columns, lookup: snapshot.lookup, height: height)
        }
      }
    }
    .frame(width: max(columns.width, viewport.width), alignment: .leading)
    .frame(minHeight: viewport.height, alignment: .topLeading)
    .coordinateSpace(.named(GridState.space))
    .overlay(alignment: .topLeading) { GridDropMarks(state: state, columns: columns, viewport: viewport, height: height) }
  }

  private var isEmpty: Bool { snapshot.rows.isEmpty && (snapshot.groups.isEmpty || LayoutActions(model).hiding(snapshot) != nil) }

  @ViewBuilder
  private func line(_ item: GridLine) -> some View {
    switch item.id {
    case .row(let place):
      if let row = item.row {
        GridRowView(row: row, group: place.group, model: model, state: state, columns: columns, lookup: snapshot.lookup, wraps: snapshot.view.options.wrapsCells, height: height)
      }
    case .group(let key):
      if let group = item.group {
        GridGroupRow(group: group, isFolded: folded.contains(key), model: model, state: state, snapshot: snapshot, columns: columns, height: height)
      }
    case .adder(let key): GridAdder(group: key, model: model, columns: columns, height: height)
    }
  }
}

/// The lines that show where a dragged row or column would go.
private struct GridDropMarks: View {
  let state: GridState
  let columns: GridColumns
  let viewport: CGSize
  let height: CGFloat

  var body: some View {
    ZStack(alignment: .topLeading) {
      if let insertion = state.insertion, let y = state.position(of: insertion) {
        ShadowColor.accent.frame(height: 2).offset(y: y - 1)
      }
      if let index = state.columnInsertion {
        ShadowColor.accent.frame(width: 2).placed(x: columns.position(of: index, offset: state.scroll.place.offset.x) - 1)
      }
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}
