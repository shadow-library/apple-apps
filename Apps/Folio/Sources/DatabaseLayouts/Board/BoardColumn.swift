import FolioCore
import ShadowDesignSystem
import SwiftUI

/// A column of a board with its cards, which scroll by themselves.
struct BoardColumn: View {
  let column: RowGroup
  /// Nil where the view does not group.
  let group: RowGroup.Key?
  let columns: [RowGroup.Key]
  let model: DatabaseModel
  let state: BoardState
  let snapshot: DatabaseSnapshot
  let scale: CGFloat
  @Environment(\.layoutDirection) private var direction

  var body: some View {
    let place = state.column(column.key)
    let isTarget = state.insertion?.group == column.key
    VStack(alignment: .leading, spacing: 0) {
      BoardColumnHeading(column: column, group: group, columns: columns, model: model, snapshot: snapshot)
      ScrollView {
        LazyVStack(spacing: Spacing.space2) {
          ForEach(column.rows) { row in card(row, place) }
        }
        .scrollTargetLayout()
        .padding(.horizontal, Spacing.space2)
        .padding(.top, Spacing.space2)
        .coordinateSpace(.named(BoardState.cards))
        .overlay(alignment: .top) {
          if isTarget, let line = state.insertion?.line {
            ShadowColor.accent.frame(height: 2).padding(.horizontal, Spacing.space2).offset(y: max(line, 1) - 1).allowsHitTesting(false).accessibilityHidden(true)
          }
        }
        LayoutAddRowButton(identifier: DatabaseLayoutsAccessibilityID.boardNewRow(column.key)) { model.addRow(in: group) }
          .padding(.horizontal, Spacing.space3)
          .padding(.vertical, Spacing.space1)
      }
      .driven(by: place.scroll, direction)
      .onGeometryChange(for: CGFloat.self) {
        $0.frame(in: .named(BoardState.viewport)).minY
      } action: {
        place.top = $0
      }
    }
    .background(isTarget && state.insertion?.spot == nil ? ShadowColor.accentSoft : ShadowColor.surfaceWell, in: shape)
    .overlay { shape.strokeBorder(isTarget ? ShadowColor.accent : .clear) }
    .clipShape(shape)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Text(verbatim: LayoutWords.title(of: column.key, in: snapshot, ValueText(shown: snapshot.lookup))))
  }

  private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Radius.xl, style: .continuous) }

  private func card(_ row: DatabaseRow, _ place: BoardColumnState) -> some View {
    let id = RowPlace(row: row.id, group: group)
    return RowCard(
      row: row, group: group, model: model, snapshot: snapshot, previews: state.previews.previews, pictureHeight: CardSizes.picture(snapshot.view.options.cardSize) * scale,
      isCursor: state.cursor == id
    ) {
      state.cursor = id
    }
    .modifier(LayoutRowDrag(row: row, group: group, model: model))
    .modifier(CardPreviewLoading(row: row.id, previews: snapshot.view.options.preview == .content ? state.previews : nil))
    .reportsFrame(of: row.id, to: place.frames, in: BoardState.cards)
    .id(id)
  }
}

/// Asks for the content of a card while it is on screen.
struct CardPreviewLoading: ViewModifier {
  let row: PageID
  let previews: CardPreviews?

  func body(content: Content) -> some View { content.onAppear { previews?.appeared(row) }.onDisappear { previews?.disappeared(row) } }
}

/// The name of a column with its count, a button for a new card, and what else can be done with it. The name is what the column is dragged by.
private struct BoardColumnHeading: View {
  let column: RowGroup
  let group: RowGroup.Key?
  let columns: [RowGroup.Key]
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot

  private var actions: LayoutActions { LayoutActions(model) }

  var body: some View {
    HStack(spacing: Spacing.space1) {
      title
      Spacer(minLength: Spacing.space1)
      IconButton(title: Text("Add Card", tableName: "DatabaseLayouts"), systemImage: "plus", identifier: DatabaseLayoutsAccessibilityID.boardAdd(column.key)) {
        model.addRow(in: group, at: actions.canArrange ? .first : .last)
      }
      if group != nil {
        Menu {
          menu.shadowMenuContent()
        } label: {
          Label(title: { Text("Column Options", tableName: "DatabaseLayouts") }, icon: { Image(systemName: "ellipsis") })
            .labelStyle(.iconOnly)
            .frame(minWidth: IconButton.side, minHeight: IconButton.side)
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(Text("Column Options", tableName: "DatabaseLayouts"))
        .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.boardColumnMenu(column.key))
      }
    }
    .foregroundStyle(ShadowColor.textSecondary)
    .padding(.leading, Spacing.space3)
    .padding(.trailing, Spacing.space1)
    .padding(.vertical, Spacing.space1)
  }

  @ViewBuilder
  private var title: some View {
    let text = ValueText(shown: snapshot.lookup)
    let words = LayoutWords.title(of: column.key, in: snapshot, text)
    let heading = VStack(alignment: .leading, spacing: Spacing.space05) {
      HStack(spacing: Spacing.space2) {
        LayoutGroupTitle(column.key, in: snapshot, text)
        Text(column.rows.count, format: .number).shadowFont(.footnote).monospacedDigit()
      }
      ForEach(calculated, id: \.field.key) { entry in
        GridCalculationText(function: entry.function, value: entry.value, field: entry.field, lookup: snapshot.lookup).shadowFont(.caption).lineLimit(1)
      }
    }
    .frame(minHeight: IconButton.side)
    .contentShape(Rectangle())
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: words))
    .accessibilityValue(Text("\(column.rows.count) rows", tableName: "DatabaseLayouts"))
    .accessibilityAddTraits(.isHeader)
    if actions.option(of: column.key) != nil, !model.isLocked {
      heading.onDrag { LayoutDrag.shared.begin(.group(column.key), of: model.database, names: [words]) }
    } else {
      heading
    }
  }

  /// What the view works out for a column, as a table does for a group.
  private var calculated: [(field: DatabaseField, function: RollupFunction, value: ComputedValue)] {
    snapshot.fields.compactMap { field in
      guard let function = snapshot.view.options.calculations[field.key], let value = column.calculations[field.key] else { return nil }
      return (field, function, value)
    }
  }

  @ViewBuilder
  private var menu: some View {
    if let option = actions.option(of: column.key) {
      move(option, by: -1, Text("Move Left", tableName: "DatabaseLayouts"), "arrow.left", DatabaseLayoutsAccessibilityID.boardColumnLeft)
      move(option, by: 1, Text("Move Right", tableName: "DatabaseLayouts"), "arrow.right", DatabaseLayoutsAccessibilityID.boardColumnRight)
      Divider()
    }
    Button {
      actions.setGroups([column.key], hidden: true)
    } label: {
      Label(title: { Text("Hide Column", tableName: "DatabaseLayouts") }, icon: { Image(systemName: "eye.slash") })
    }
    .disabled(model.isLocked)
    .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.boardColumnHide)
  }

  private func move(_ option: OptionID, by step: Int, _ title: Text, _ symbol: String, _ identifier: String) -> some View {
    let options = columns.compactMap(actions.option)
    let target = options.firstIndex(of: option).map { $0 + step }.flatMap { options.indices.contains($0) ? options[$0] : nil }
    return Button {
      if let target { actions.moveOption(option, to: step < 0 ? .before(target) : .after(target)) }
    } label: {
      Label(title: { title }, icon: { Image(systemName: symbol) })
    }
    .disabled(target == nil || model.isLocked)
    .accessibilityIdentifier(identifier)
  }
}

/// An empty column that makes room for the others. Cards can be dropped on it, and a click opens it.
struct BoardStrip: View {
  let column: RowGroup
  let model: DatabaseModel
  let state: BoardState
  let snapshot: DatabaseSnapshot

  var body: some View {
    let text = ValueText(shown: snapshot.lookup)
    Button {
      state.opened.insert(column.key)
    } label: {
      QuarterTurn {
        HStack(spacing: Spacing.space2) {
          LayoutGroupTitle(column.key, in: snapshot, text)
          Text(verbatim: "0").shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
        }
        .rotationEffect(.degrees(90))
      }
      .padding(.vertical, Spacing.space3)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
      .background(state.insertion?.group == column.key ? ShadowColor.accentSoft : ShadowColor.surfaceWell, in: RoundedRectangle(cornerRadius: Radius.xl, style: .continuous))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: LayoutWords.title(of: column.key, in: snapshot, text)))
    .accessibilityValue(Text("Empty", tableName: "DatabaseLayouts"))
    .accessibilityHint(Text("Opens the column", tableName: "DatabaseLayouts"))
    .accessibilityAddTraits(.isButton)
    .accessibilityAction { state.opened.insert(column.key) }
    .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.boardStrip(column.key))
  }
}

/// Gives a view that is turned by a quarter the room it takes then.
private struct QuarterTurn: Layout {
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let size = subviews.first?.sizeThatFits(ProposedViewSize(width: proposal.height, height: proposal.width)) ?? .zero
    return CGSize(width: size.height, height: size.width)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    subviews.first?.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center, proposal: ProposedViewSize(width: bounds.height, height: bounds.width))
  }
}

/// The columns that were taken off the board, each a click away from coming back.
private struct HiddenColumnRow: View {
  let column: RowGroup
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot

  var body: some View {
    HStack(spacing: Spacing.space2) {
      LayoutGroupTitle(column.key, in: snapshot, ValueText(shown: snapshot.lookup))
      Text(column.rows.count, format: .number).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary).monospacedDigit()
      Spacer(minLength: 0)
      IconButton(title: Text("Show Column", tableName: "DatabaseLayouts"), systemImage: "eye", identifier: DatabaseLayoutsAccessibilityID.boardShow(column.key)) {
        LayoutActions(model).setGroups([column.key], hidden: false)
      }
      .foregroundStyle(ShadowColor.textSecondary)
      .disabled(model.isLocked)
    }
  }
}

struct BoardHiddenColumns: View {
  let columns: [RowGroup]
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space1) {
        Text("Hidden columns", tableName: "DatabaseLayouts")
          .shadowFont(.subheadline)
          .foregroundStyle(ShadowColor.textSecondary)
          .frame(minHeight: IconButton.side)
          .accessibilityAddTraits(.isHeader)
        ForEach(columns) { HiddenColumnRow(column: $0, model: model, snapshot: snapshot) }
      }
      .padding(Spacing.space2)
    }
  }
}
