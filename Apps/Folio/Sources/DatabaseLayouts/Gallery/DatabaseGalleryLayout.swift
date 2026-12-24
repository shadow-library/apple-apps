import FolioCore
import ShadowDesignSystem
import SwiftUI

struct DatabaseGalleryLayout: View {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot
  @State private var state = GalleryState()
  @ScaledMetric(relativeTo: .body) private var textScale: CGFloat = 1

  var body: some View {
    Group {
      if snapshot.rows.isEmpty, snapshot.groups.isEmpty || LayoutActions(model).hiding(snapshot) != nil {
        LayoutEmptyState(model: model, snapshot: snapshot)
      } else {
        GeometryReader { proxy in GalleryView(model: model, state: state, snapshot: snapshot, viewport: proxy.size, scale: min(textScale, 1.6)) }
      }
    }
    .modifier(LayoutExtent(style: model.style, height: naturalHeight))
    .modifier(LayoutUpkeep(model: model, snapshot: snapshot, folds: state.folds))
    .task(id: state.previews.wanted) { await state.previews.observe(model.services.workspace) }
  }

  private var naturalHeight: CGFloat {
    let folded = state.folds.folded(snapshot.groups)
    let groups = snapshot.groups.isEmpty ? [snapshot.rows.count] : snapshot.groups.filter { !folded.contains($0.key) }.map(\.rows.count)
    // Two cards to a line, as in the text of a page of the usual width.
    let lines = groups.reduce(0) { $0 + ($1 + 1) / 2 }
    return CGFloat(lines) * (CardSizes.picture(snapshot.view.options.cardSize) + 88) + CGFloat(snapshot.groups.count + 1) * ShadowMetrics.tapTarget
  }
}

@MainActor
@Observable
final class GalleryState {
  nonisolated static let space = "folio-gallery"

  let scroll = ScrollDriver()
  let folds = GroupFolds()
  let previews = CardPreviews()
  @ObservationIgnored let frames = ItemFrames<RowPlace>()
  @ObservationIgnored let headings = ItemFrames<RowGroup.Key>()
  var cursor: RowPlace?
  private(set) var insertion: GalleryInsertion?

  func reveal(_ place: RowPlace) {
    if let frame = frames[place] { scroll.reveal(CGRect(x: 0, y: frame.minY - Spacing.space3, width: 1, height: frame.height + 2 * Spacing.space3)) } else { scroll.position.scrollTo(id: place, anchor: .center) }
  }

  func drag(at point: CGPoint, _ model: DatabaseModel, _ snapshot: DatabaseSnapshot) -> Bool {
    guard let (_, source) = LayoutDrag.shared.rows(in: model.database) else { return false }
    let actions = LayoutActions(model)
    let update = { @MainActor [self] in
      let new = place(at: scroll.frame(at: point), source, actions, snapshot)
      if new != insertion { insertion = new }
    }
    update()
    scroll.follow(point, .vertical, update)
    return insertion != nil
  }

  private func place(at point: CGPoint, _ source: RowGroup.Key?, _ actions: LayoutActions, _ snapshot: DatabaseSnapshot) -> GalleryInsertion? {
    if let heading = headings.frames.first(where: { $0.value.contains(point) })?.key {
      return heading == source || !actions.canChangeGroup(snapshot) ? nil : GalleryInsertion(group: heading)
    }
    guard let insertion = GalleryInsertion(at: point, in: frames.frames, arranges: actions.canArrange, isReversed: scroll.axis.isReversed, spacing: Spacing.space3) else { return nil }
    if insertion.group == source || snapshot.groups.isEmpty { return actions.canArrange ? insertion : nil }
    return actions.canChangeGroup(snapshot) ? insertion : nil
  }

  func stopDragging() {
    scroll.stop()
    if insertion != nil { insertion = nil }
  }

  func drop(_ model: DatabaseModel) -> Bool {
    guard let insertion, let (rows, source) = LayoutDrag.shared.rows(in: model.database) else { return false }
    LayoutActions(model).drop(rows, from: source, to: insertion.group, at: insertion.spot)
    return true
  }
}

/// Where cards that are being dragged over a gallery would go.
nonisolated struct GalleryInsertion: Equatable {
  let group: RowGroup.Key?
  var spot: ListSpot<PageID>?
  /// The line beside a card that marks the spot, in the space of the content.
  var line: CGRect?

  init(group: RowGroup.Key?) {
    self.group = group
  }

  /// Beside the nearest card: before it on its leading half and after it on the other. Nil where there are no cards.
  init?(at point: CGPoint, in frames: [RowPlace: CGRect], arranges: Bool, isReversed: Bool, spacing: CGFloat) {
    guard let (place, frame) = frames.min(by: { Self.distance($0.value, point) < Self.distance($1.value, point) }) else { return nil }
    group = place.group
    guard arranges else { return }
    let isRight = point.x > frame.midX
    spot = isRight != isReversed ? .after(place.row) : .before(place.row)
    line = CGRect(x: (isRight ? frame.maxX + spacing / 2 : frame.minX - spacing / 2) - 1, y: frame.minY, width: 2, height: frame.height)
  }

  /// Lines count more than columns, so that a point beside the last card of a line still means that line.
  private static func distance(_ frame: CGRect, _ point: CGPoint) -> CGFloat {
    let across = max(frame.minX - point.x, point.x - frame.maxX, 0)
    let down = max(frame.minY - point.y, point.y - frame.maxY, 0)
    return across + down * 8
  }
}

/// How many cards of a size stand on a line, as an adaptive grid counts them.
nonisolated enum GalleryLines {
  static func count(width: CGFloat, least: CGFloat, spacing: CGFloat) -> Int { max(Int((width + spacing) / (least + spacing)), 1) }
}

private struct GalleryView: View {
  let model: DatabaseModel
  let state: GalleryState
  let snapshot: DatabaseSnapshot
  let viewport: CGSize
  let scale: CGFloat
  @Environment(\.layoutDirection) private var direction

  var body: some View {
    ScrollView {
      LazyVGrid(columns: [GridItem(.adaptive(minimum: least), spacing: Spacing.space3, alignment: .top)], alignment: .leading, spacing: Spacing.space3) {
        if snapshot.groups.isEmpty {
          cards(snapshot.rows, in: nil)
          GalleryAdder(identifier: DatabaseLayoutsAccessibilityID.galleryNewRow(nil), height: pictureHeight) { model.addRow() }
        } else {
          ForEach(snapshot.groups) { group in section(group) }
        }
      }
      .padding(Self.margin)
      .coordinateSpace(.named(GalleryState.space))
      .overlay { if let line = state.insertion?.line { DropLine(frame: line) } }
    }
    .driven(by: state.scroll, direction)
    .modifier(CardKeyboard(model: model, snapshot: snapshot, map: map, axis: .horizontal, cursor: Binding { state.cursor } set: { state.cursor = $0 }) { state.reveal($0) })
    .onDrop(
      of: [.folioRows],
      delegate: LayoutDrop(
        accepts: { LayoutDrag.shared.rows(in: model.database) != nil },
        moved: { state.drag(at: $0, model, snapshot) },
        left: { state.stopDragging() }, dropped: { _ in state.drop(model) })
    )
    .onChange(of: shownEdit, initial: true) { _, place in if let place { state.reveal(place) } }
  }

  private static let margin = Spacing.space4

  /// Two small cards still fit beside each other on the narrowest phone; larger ones never get wider than the window.
  private var least: CGFloat { min(CardSizes.least(snapshot.view.options.cardSize) * (scale > 1.3 ? 1.3 : 1), max(viewport.width - 2 * Self.margin, 80)) }

  private var pictureHeight: CGFloat { CardSizes.picture(snapshot.view.options.cardSize) }

  @ViewBuilder
  private func section(_ group: RowGroup) -> some View {
    let isFolded = state.folds.isFolded(group)
    Section {
      if !isFolded {
        cards(group.rows, in: group.key)
        GalleryAdder(identifier: DatabaseLayoutsAccessibilityID.galleryNewRow(group.key), height: pictureHeight) { model.addRow(in: group.key) }
      }
    } header: {
      LayoutGroupHeading(
        group: group, isFolded: isFolded, model: model, folds: state.folds, snapshot: snapshot, identifier: DatabaseLayoutsAccessibilityID.galleryGroup(group.key)
      )
      .background(state.insertion.map { $0.group == group.key && $0.spot == nil } == true ? ShadowColor.accentSoft : .clear, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
      .reportsFrame(of: group.key, to: state.headings, in: GalleryState.space)
    }
  }

  private func cards(_ rows: [DatabaseRow], in group: RowGroup.Key?) -> some View {
    ForEach(rows.map { GalleryCard(place: RowPlace(row: $0.id, group: group), row: $0) }) { card in
      RowCard(
        row: card.row, group: group, model: model, snapshot: snapshot, previews: state.previews.previews, pictureHeight: pictureHeight,
        keepsPicturePlace: snapshot.view.options.preview != .none, isCursor: state.cursor == card.place
      ) {
        state.cursor = card.place
      }
      .modifier(LayoutRowDrag(row: card.row, group: group, model: model))
      .modifier(CardPreviewLoading(row: card.row.id, previews: snapshot.view.options.preview == .content ? state.previews : nil))
      .reportsFrame(of: card.place, to: state.frames, in: GalleryState.space)
    }
  }

  private var map: CardMap {
    let count = GalleryLines.count(width: viewport.width - 2 * Self.margin, least: least, spacing: Spacing.space3)
    let groups =
      snapshot.groups.isEmpty
      ? [snapshot.rows.map { RowPlace(row: $0.id, group: nil) }]
      : snapshot.groups.filter { !state.folds.isFolded($0) }.map { group in group.rows.map { RowPlace(row: $0.id, group: group.key) } }
    return CardMap(lines: groups, perLine: count)
  }

  private var shownEdit: RowPlace? {
    guard let place = model.editing, snapshot.rows.contains(where: { $0.id == place.row }) else { return nil }
    return RowPlace(row: place.row, group: place.group)
  }
}

/// A card in one of the groups it belongs to.
private struct GalleryCard: Identifiable {
  let place: RowPlace
  let row: DatabaseRow

  var id: RowPlace { place }
}

/// An outline where the next card would be.
private struct GalleryAdder: View {
  let identifier: String
  let height: CGFloat
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Label(title: { Text("New Row", tableName: "DatabaseLayouts") }, icon: { Image(systemName: "plus") })
        .shadowFont(.subheadline)
        .foregroundStyle(ShadowColor.textSecondary)
        .frame(maxWidth: .infinity, minHeight: max(height / 2, ShadowMetrics.tapTarget))
        .overlay { RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).strokeBorder(ShadowColor.borderDefault, style: StrokeStyle(lineWidth: 1, dash: [4, 4])) }
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier(identifier)
  }
}
