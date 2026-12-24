import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// The properties of a row, on the row's own page.
struct RowPropertiesPanel: View {
  let row: PageID
  @Environment(FolioServices.self) private var services
  @Environment(FolioWindowModel.self) private var window

  var body: some View { RowPanel(row: row, changes: RowChanges(workspace: services.workspace, window: window)).id(row) }
}

private struct RowPanel: View {
  let row: PageID
  @State private var changes: RowChanges
  @State private var detail = ReadObserver<Loaded?>()
  @State private var editing: FieldKey?
  @State private var showsHidden = false
  @Environment(FolioServices.self) private var services
  @Environment(\.undoManager) private var undoManager

  init(row: PageID, changes: RowChanges) {
    self.row = row
    _changes = State(initialValue: changes)
  }

  nonisolated private struct Loading: Hashable {
    let day: CivilDate
    let attempt: Int
  }

  nonisolated private struct Loaded: Sendable, Equatable {
    let detail: RowDetail
    let isEditable: Bool
  }

  @State private var attempt = 0

  var body: some View {
    Group {
      switch detail.state {
      case .loading: Color.clear.frame(height: IconButton.side)
      case .failed(let failure):
        ShadowCallout(
          Text(verbatim: failure.headline), message: failure.detail.map { Text(verbatim: $0) }, intent: .danger, identifier: DatabaseAccessibilityID.rowPanelFailed
        ) {
          Button {
            attempt += 1
          } label: {
            Text("Try Again", tableName: "Database")
          }
          .accessibilityIdentifier(DatabaseAccessibilityID.tryAgain)
        }
      case .loaded(let loaded): if let loaded { items(loaded.detail, isEditable: loaded.isEditable) }
      }
    }
    .shadowFont(.body)
    .onChange(of: undoManager, initial: true) { _, manager in changes.undoManager = manager }
    .task(id: Loading(day: services.day.today, attempt: attempt)) {
      let (row, workspace) = (row, services.workspace)
      await detail.run({
        workspace.observe(DatabaseContext.kinds.union([.settings])) { reads in
          let context = DatabaseContext(workspace.moment(), firstWeekday: try reads.settings().weekStart ?? DeviceWeek.start, formulas: FormulaEngine.compile)
          guard let detail = try RowDetail.load(row, context: context, in: reads), let header = try PageHeader.load(row, in: reads) else { return nil }
          return Loaded(detail: detail, isEditable: header.isEditable)
        }
      })
    }
  }

  private func items(_ detail: RowDetail, isEditable: Bool) -> some View {
    // Tags stay out of the way until there are some; the times never ask for attention.
    let shown = detail.items.filter { $0.field.isVisible || $0.field.key == .tags && ($0.value != .empty || editing == .tags && !showsHidden) }
    let hidden = detail.items.filter { item in !shown.contains { $0.id == item.id } }
    let keys = shown.map(\.field.key)
    return VStack(alignment: .leading, spacing: 0) {
      ForEach(shown + (showsHidden ? hidden : []), id: \.field.key) { item in
        RowPanelItem(row: row, item: item, detail: detail, isEditable: isEditable, changes: changes, siblings: keys, editing: $editing)
      }
      HStack(spacing: Spacing.space4) {
        if !detail.database.isLocked { AddPropertyButton(database: detail.database.id) }
        if !hidden.isEmpty {
          Button {
            showsHidden.toggle()
          } label: {
            Label {
              showsHidden ? Text("Hide \(hidden.count) Properties", tableName: "Database") : Text("Show \(hidden.count) More Properties", tableName: "Database")
            } icon: {
              Image(systemName: showsHidden ? "chevron.up" : "chevron.down")
            }
          }
          .accessibilityIdentifier(DatabaseAccessibilityID.rowPanelHidden)
        }
      }
      .buttonStyle(.shadowPlain)
      .controlSize(.small)
      .padding(.top, Spacing.space1)
    }
    .shadowAnimation(.fast, value: showsHidden)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier(DatabaseAccessibilityID.rowPanel)
  }
}

/// One property: its name with a menu, and its value, which a click turns into its editor.
private struct RowPanelItem: View {
  let row: PageID
  let item: RowDetail.Item
  let detail: RowDetail
  let isEditable: Bool
  let changes: RowChanges
  let siblings: [FieldKey]
  @Binding var editing: FieldKey?
  @State private var isTargeted = false
  @State private var isHovering = false
  @State private var request: PanelPage?
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.horizontalSizeClass) private var sizeClass

  private var field: DatabaseField { item.field }
  private var name: String { DatabaseWords.name(of: field) }
  private var key: String { RowKey.make(field.key.text) }
  private var canEdit: Bool { field.isEditable && isEditable }

  var body: some View {
    let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(alignment: .top, spacing: Spacing.space2))
    layout {
      label.frame(width: typeSize.isAccessibilitySize ? nil : sizeClass == .compact ? 124 : 168, alignment: .leading)
      value
    }
    .overlay(alignment: .top) { if isTargeted { Capsule().fill(ShadowColor.accent).frame(height: Spacing.space05) } }
    .propertyReordering(detail.database.isLocked ? nil : field.key, isTargeted: $isTargeted) { moved, target in
      guard let from = siblings.firstIndex(of: .property(moved)), let to = siblings.firstIndex(of: .property(target)) else { return }
      move(moved, to: from < to ? .after(target) : .before(target))
    }
  }

  @ViewBuilder
  private var label: some View {
    let words = Label {
      Text(verbatim: name).lineLimit(1)
    } icon: {
      Image(systemName: DatabaseWords.symbol(of: field.form)).frame(width: Spacing.space5)
    }
    .foregroundStyle(ShadowColor.textSecondary)
    .frame(maxWidth: .infinity, minHeight: Self.height, alignment: .leading)
    .contentShape(Rectangle())
    if case .property(let property) = field.key, !detail.database.isLocked {
      Menu {
        Button {
          request = .field(field.key)
        } label: {
          Label(title: { Text("Edit Property…", tableName: "Database") }, icon: { Image(systemName: "slider.horizontal.3") })
        }
        .accessibilityIdentifier(DatabaseAccessibilityID.rowPanelEdit)
        if canEdit, item.value != .empty {
          Button {
            changes.apply(LocalizedStringResource("Edit Value", table: "Database")) { [row, key = field.key] writes in try await writes.set(nil, of: key, in: [row]) }
          } label: {
            Label(title: { Text("Clear Value", tableName: "Database") }, icon: { Image(systemName: "xmark.circle") })
          }
          .accessibilityIdentifier(DatabaseAccessibilityID.rowPanelClear)
        }
        MoveMenuItems(
          canMoveUp: siblings.first != field.key, canMoveDown: siblings.last(where: { if case .property = $0 { true } else { false } }) != field.key,
          upIdentifier: DatabaseAccessibilityID.rowPanelUp, downIdentifier: DatabaseAccessibilityID.rowPanelDown
        ) { step in
          let ids = siblings.compactMap { if case .property(let id) = $0 { id } else { nil } }
          if let spot = ListStep.spot(of: property, by: step, in: ids) { move(property, to: spot) }
        }
      } label: {
        words
      }
      .menuStyle(.button)
      .buttonStyle(.plain)
      .menuIndicator(.hidden)
      .accessibilityLabel(Text("Options for \(name)", tableName: "Database"))
      .accessibilityIdentifier(DatabaseAccessibilityID.rowPanelMenu(key))
      .modifier(RowPropertyPresenter(page: $request, database: detail.database.id))
    } else {
      words
    }
  }

  @ViewBuilder
  private var value: some View {
    if editing == field.key {
      CellEditor(rows: [row], field: field, value: item.value, lookup: detail.lookup, changes: changes, onExit: leave)
        .padding(.horizontal, Spacing.space2)
        .padding(.vertical, Spacing.space1)
        .frame(minHeight: Self.height)
        .background(ShadowColor.surfaceWell, in: shape)
    } else {
      CellView(value: item.value, field: field, lookup: detail.lookup, style: .panel)
        // The button beneath says the value already; only what opens something is worth a stop of its own.
        .accessibilityHidden(canEdit && !CellContent(item.value, field: field).opensSomething)
        .padding(.horizontal, Spacing.space2)
        .padding(.vertical, Spacing.space1)
        .frame(minHeight: Self.height)
        // Beneath the value, so that its links stay links and everything around them edits.
        .background { if canEdit { edit } }
        .onHover { isHovering = $0 }
    }
  }

  private var edit: some View {
    Button {
      editing = field.key
    } label: {
      shape.fill(isHovering ? ShadowColor.bgHover : .clear).contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text("Edit \(name)", tableName: "Database"))
    .accessibilityValue(Text(verbatim: ValueText(shown: detail.lookup).string(for: item.value, in: field)))
    .accessibilityIdentifier(DatabaseAccessibilityID.rowPanelValue(key))
  }

  private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Radius.md, style: .continuous) }
  private static var height: CGFloat { ShadowDensity.current == .touch ? ShadowMetrics.tapTarget : ShadowMetrics.rowMac }

  /// Tab goes on to the next property that is typed into, since the others open a panel or ask.
  private func leave(_ exit: CellExit) {
    guard editing == field.key else { return }
    let step = exit == .next ? 1 : exit == .previous ? -1 : 0
    guard step != 0, let index = siblings.firstIndex(of: field.key) else {
      editing = nil
      return
    }
    let candidates = step > 0 ? Array(siblings[(index + 1)...]) : siblings[..<index].reversed()
    editing = candidates.first { key in
      guard let item = detail[key], item.value != .unsupported, case let field = item.field, field.isEditable, case .text = CellEditorKind(field) else { return false }
      return true
    }
  }

  private func move(_ property: PropertyID, to spot: ListSpot<PropertyID>) {
    let changes = changes
    changes.window.perform(DatabaseErrors.headline) { try await changes.writes.moveProperty(property, to: spot) }
  }
}

private struct AddPropertyButton: View {
  let database: PageID
  @State private var request: PanelPage?

  var body: some View {
    Button {
      request = .newProperty
    } label: {
      Label(title: { Text("Add a Property", tableName: "Database") }, icon: { Image(systemName: "plus") })
    }
    .accessibilityIdentifier(DatabaseAccessibilityID.rowPanelAdd)
    .modifier(RowPropertyPresenter(page: $request, database: database))
  }
}

/// Opens the settings of the database from the page of one of its rows, which has not loaded the rows around it.
private struct RowPropertyPresenter: ViewModifier {
  @Binding var page: PanelPage?
  let database: PageID
  @Environment(FolioServices.self) private var services
  @Environment(FolioWindowModel.self) private var window

  func body(content: Content) -> some View {
    content.databasePopover(
      isPresented: Binding(get: { page != nil }, set: { if !$0 { page = nil } }), title: Text("Property", tableName: "Database"),
      closeIdentifier: DatabaseAccessibilityID.panelDone, width: nil
    ) {
      RowPropertyPanel(model: DatabaseModel(database: database, style: .inline(nil), services: services, window: window), page: page ?? .properties)
    }
  }
}

private struct RowPropertyPanel: View {
  @State private var model: DatabaseModel
  let page: PanelPage

  init(model: DatabaseModel, page: PanelPage) {
    _model = State(initialValue: model)
    self.page = page
  }

  var body: some View { DatabasePanel(model: model, root: page).environment(\.isWithoutView, true).task(id: model.loading) { await model.observe() } }
}

extension View {
  /// Only a property of the database has a place among the others; tags and times stay at the end.
  @ViewBuilder
  fileprivate func propertyReordering(_ key: FieldKey?, isTargeted: Binding<Bool>, move: @escaping (PropertyID, PropertyID) -> Void) -> some View {
    if case .property(let property)? = key {
      draggable(DatabaseItem.property(property))
        .dropDestination(for: DatabaseItem.self) { items, _ in
          guard case .property(let moved)? = items.first, moved != property else { return false }
          move(moved, property)
          return true
        } isTargeted: {
          isTargeted.wrappedValue = $0
        }
    } else {
      self
    }
  }
}
