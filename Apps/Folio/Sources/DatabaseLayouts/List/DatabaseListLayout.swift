import FolioCore
import ShadowDesignSystem
import SwiftUI
import UniformTypeIdentifiers

struct DatabaseListLayout: View {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot
  @State private var folds = GroupFolds()

  var body: some View {
    Group {
      if snapshot.rows.isEmpty, snapshot.groups.isEmpty || LayoutActions(model).hiding(snapshot) != nil {
        LayoutEmptyState(model: model, snapshot: snapshot)
      } else {
        RowList(model: model, snapshot: snapshot, folds: folds)
      }
    }
    .modifier(LayoutExtent(style: model.style, height: naturalHeight))
    .modifier(LayoutUpkeep(model: model, snapshot: snapshot, folds: folds))
  }

  private var naturalHeight: CGFloat {
    let folded = folds.folded(snapshot.groups)
    let lines = snapshot.groups.isEmpty ? snapshot.rows.count + 1 : snapshot.groups.reduce(0) { $0 + (folded.contains($1.key) ? 1 : $1.rows.count + 2) }
    return CGFloat(lines) * (ShadowMetrics.tapTarget + Spacing.space2)
  }
}

/// The rows in the platform's own list, which brings its selection, its swipes and its keyboard along.
private struct RowList: View {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot
  let folds: GroupFolds
  @State private var chosen: Set<RowPlace> = []
  @State private var cursor: RowPlace?
  #if os(macOS)
    @FocusState private var isFocused: Bool
  #endif

  private var actions: LayoutActions { LayoutActions(model) }

  var body: some View {
    ScrollViewReader { proxy in
      list
        .scrollContentBackground(.hidden)
        .onChange(of: shownEdit, initial: true) { _, place in if let place { proxy.scrollTo(place) } }
        #if os(iOS)
          .modifier(CardKeyboard(model: model, snapshot: snapshot, map: map, axis: .vertical, cursor: $cursor) { proxy.scrollTo($0) })
        #endif
    }
  }

  #if os(macOS)
    private var list: some View {
      List(selection: $chosen) { sections }
        .listStyle(.inset)
        .environment(\.isListFocused, isFocused)
        .focused($isFocused)
        .contextMenu(forSelectionType: RowPlace.self) { places in
          if let place = places.first { LayoutRowMenu(row: place.row, group: place.group, model: model).shadowMenuContent() }
        } primaryAction: { places in
          if let place = places.first { model.open(place.row) }
        }
        .onKeyPress(.return) {
          guard model.editing == nil, chosen.count == 1, let place = chosen.first else { return .ignored }
          model.open(place.row)
          return .handled
        }
        .onDeleteCommand { if !model.selection.isEmpty { model.trash(snapshot.rows.map(\.id).filter(model.selection.contains)) } }
        .onChange(of: chosen) {
          let rows = Set(chosen.map(\.row))
          if rows != model.selection { model.selection = rows }
        }
        .onChange(of: model.selection, initial: true) {
          if Set(chosen.map(\.row)) != model.selection { chosen = Set(map.lists.joined().filter { model.selection.contains($0.row) }) }
        }
    }
  #else
    private var list: some View { List { sections }.listStyle(.plain) }
  #endif

  @ViewBuilder
  private var sections: some View {
    if snapshot.groups.isEmpty {
      rows(snapshot.rows, in: nil)
      adder(nil)
    } else {
      ForEach(snapshot.groups) { group in
        let isFolded = folds.isFolded(group)
        Section {
          if !isFolded {
            rows(group.rows, in: group.key)
            adder(group.key)
          }
        } header: {
          LayoutGroupHeading(group: group, isFolded: isFolded, model: model, folds: folds, snapshot: snapshot, identifier: DatabaseLayoutsAccessibilityID.listGroup(group.key))
            .textCase(nil)
            #if os(iOS)
              .modifier(ListRowInsertion(type: .folioRows, accepts: { accepts($0, in: group.key) }) { _, _ in insert(at: 0, among: group.rows, in: group.key) })
            #endif
        }
      }
    }
  }

  @ViewBuilder
  private func rows(_ rows: [DatabaseRow], in group: RowGroup.Key?) -> some View {
    let content = ForEach(rows) { row in
      let place = RowPlace(row: row.id, group: group)
      ListRow(row: row, group: group, model: model, snapshot: snapshot)
        .modifier(LayoutListRowDrag(row: row, group: group, model: model))
        #if os(iOS)
          .modifier(
            ListRowInsertion(type: .folioRows, accepts: { accepts($0, in: group) }) { _, edge in
              insert(at: (rows.firstIndex { $0.id == row.id } ?? rows.count) + (edge == .bottom ? 1 : 0), among: rows, in: group)
            })
        #endif
        .listRowBackground(background(place))
        .listRowSeparatorTint(ShadowColor.borderSubtle)
        .tag(place)
        .id(place)
    }
    #if os(macOS)
      if actions.canArrange || group != nil && actions.canChangeGroup(snapshot) {
        content.onInsert(of: [.folioRows]) { index, _ in insert(at: index, among: rows, in: group) }
      } else {
        content
      }
    #else
      // A list lets its rows be dragged only where it also takes something between them.
      content.onInsert(of: [.folioRows]) { index, providers in if accepts(DragName.names(in: providers), in: group) { insert(at: index, among: rows, in: group) } }
    #endif
  }

  #if os(iOS)
    private func accepts(_ names: [String], in group: RowGroup.Key?) -> Bool {
      guard LayoutDrag.shared.settle(on: names), let (moved, taken) = LayoutDrag.shared.rows(in: model.database) else { return false }
      return actions.canDrop(moved, from: taken, to: group, snapshot)
    }
  #endif

  private func background(_ place: RowPlace) -> Color? {
    #if os(macOS)
      nil
    #else
      model.selection.contains(place.row) || cursor == place ? ShadowColor.accentSoft : ShadowColor.surfaceApp
    #endif
  }

  private func insert(at index: Int, among rows: [DatabaseRow], in group: RowGroup.Key?) {
    guard let (moved, taken) = LayoutDrag.shared.rows(in: model.database) else { return }
    let spot: ListSpot<PageID> = rows.indices.contains(index) ? .before(rows[index].id) : rows.last.map { .after($0.id) } ?? .last
    actions.drop(moved, from: LayoutActions.source(of: moved, taken: taken, chosen: map.lists.joined().filter(chosen.contains), to: group), to: group, at: spot)
    LayoutDrag.shared.end()
  }

  private func adder(_ group: RowGroup.Key?) -> some View {
    LayoutAddRowButton(identifier: DatabaseLayoutsAccessibilityID.listNewRow(group)) { model.addRow(in: group) }
      .listRowBackground(ShadowColor.surfaceApp)
      .listRowSeparator(.hidden)
  }

  private var map: CardMap {
    let groups = snapshot.groups.filter { !folds.isFolded($0) }
    let lists =
      snapshot.groups.isEmpty ? [snapshot.rows.map { RowPlace(row: $0.id, group: nil) }] : groups.map { group in group.rows.map { RowPlace(row: $0.id, group: group.key) } }
    return CardMap(lists, wraps: true)
  }

  private var shownEdit: RowPlace? {
    guard let place = model.editing, snapshot.rows.contains(where: { $0.id == place.row }) else { return nil }
    return RowPlace(row: place.row, group: place.group)
  }
}

/// A row on a line: its title, and what the view shows of it at the end, or below where the line is short.
struct ListRow: View {
  let row: DatabaseRow
  let group: RowGroup.Key?
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot
  @State private var isHovering = false
  @Environment(\.horizontalSizeClass) private var sizeClass
  @Environment(\.dynamicTypeSize) private var typeSize

  private var isEditing: Bool { model.editing == CellPlace(row: row.id, field: .title, group: group) }
  private var isSelected: Bool { model.selection.contains(row.id) }

  var body: some View {
    let fields = snapshot.cardFields(of: row).filter { $0.key != snapshot.grouping?.field }
    let content = HStack(spacing: Spacing.space3) {
      if ShadowDensity.current == .touch, !model.selection.isEmpty { SelectionMark(isSelected: isSelected) }
      line(fields)
    }
    .frame(minHeight: ShadowDensity.current == .touch ? ShadowMetrics.tapTarget - Spacing.space4 : ShadowMetrics.rowMac)
    .contentShape(Rectangle())
    .onHover { isHovering = $0 }
    interactive(content)
      .accessibilityElement(children: isEditing ? .contain : .ignore)
      .accessibilityLabel(Text(verbatim: LayoutWords.title(of: row)))
      .accessibilityValue(Text(verbatim: RowSpeech.text(row, fields, ValueText(shown: snapshot.lookup))))
      .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
      .accessibilityAction { LayoutActions(model).tap(row.id) }
      .modifier(RowMoveActions(row: row.id, group: group, model: model))
      .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.listRow(row.id))
      .swipeActions(edge: .trailing) {
        Button(role: .destructive) {
          model.trash([row.id])
        } label: {
          Label(title: { Text("Move to Trash", tableName: "DatabaseLayouts") }, icon: { Image(systemName: "trash") })
        }
        .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.listSwipeTrash)
      }
      .swipeActions(edge: .leading) {
        Button {
          model.duplicate([row.id])
        } label: {
          Label(title: { Text("Duplicate", tableName: "DatabaseLayouts") }, icon: { Image(systemName: "plus.square.on.square") })
        }
        .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.listSwipeDuplicate)
      }
  }

  /// The Mac's list selects with a click, opens with a second one and brings the menu; on touch a tap opens.
  @ViewBuilder
  private func interactive(_ content: some View) -> some View {
    #if os(macOS)
      content.modifier(SelectedRowInk(isSelected: isSelected))
    #else
      content.onTapGesture { if !isEditing { LayoutActions(model).tap(row.id) } }.contextMenu { LayoutRowMenu(row: row.id, group: group, model: model).shadowMenuContent() }
    #endif
  }

  @ViewBuilder
  private func line(_ fields: [DatabaseField]) -> some View {
    if isEditing {
      LayoutTitleEditor(row: row, model: model, snapshot: snapshot)
    } else if sizeClass == .compact || typeSize.isAccessibilitySize {
      VStack(alignment: .leading, spacing: Spacing.space1) {
        LayoutRowTitle(row: row, lines: 2)
        if !fields.isEmpty { ShadowFlowLayout(spacing: Spacing.space2, lineSpacing: Spacing.space1) { values(fields) } }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    } else {
      LayoutRowTitle(row: row).layoutPriority(1)
      Spacer(minLength: Spacing.space4)
      HStack(spacing: Spacing.space3) { values(fields) }.lineLimit(1)
      if isHovering, ShadowDensity.current == .compact { openButton }
    }
  }

  private func values(_ fields: [DatabaseField]) -> some View {
    ForEach(fields) { field in
      CellView(value: row[field.key], field: field, lookup: snapshot.lookup, style: .card).frame(maxWidth: 220, alignment: .trailing).help(
        Text(verbatim: LayoutWords.name(of: field)))
    }
  }

  private var openButton: some View {
    IconButton(title: Text("Open", tableName: "DatabaseLayouts"), systemImage: "arrow.up.left.and.arrow.down.right", identifier: DatabaseLayoutsAccessibilityID.listOpen(row.id)) {
      model.open(row.id)
    }
    .foregroundStyle(ShadowColor.textSecondary)
  }
}

#if os(macOS)
  extension EnvironmentValues {
    @Entry fileprivate var isListFocused = false
  }

  /// The system fills a selected row with the accent while the list has the focus, which the names, dates and chips of a light window cannot be read on. It tells only
  /// styles so, and not views.
  private struct SelectedRowInk: ViewModifier {
    let isSelected: Bool
    @Environment(\.isListFocused) private var isListFocused
    @Environment(\.appearsActive) private var appearsActive
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View { content.environment(\.colorScheme, isSelected && isListFocused && appearsActive ? .dark : scheme) }
  }
#endif
