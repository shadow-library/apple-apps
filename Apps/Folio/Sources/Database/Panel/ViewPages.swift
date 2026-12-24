import FolioCore
import ShadowDesignSystem
import SwiftUI

/// Everything about the view on screen, and the few settings of the database itself.
struct OptionsPage: View {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot
  @Environment(PanelPath.self) private var path

  var body: some View {
    let view = model.view ?? snapshot.view
    Form {
      Section {
        PanelNameField(
          title: Text(DatabaseWords.name(of: snapshot.layout)), name: view.name, identifier: DatabaseAccessibilityID.viewName, allowsEmpty: true
        ) { name in model.configure { writes in try await writes.renameView(view.id, to: name) } }
        PanelLink(
          title: Text("Layout", tableName: "Database"), value: Text(DatabaseWords.name(of: snapshot.layout)), symbol: DatabaseWords.symbol(of: snapshot.layout),
          identifier: DatabaseAccessibilityID.optionsLayout
        ) { path.push(.layout) }
        PanelLink(title: Text("Icon", tableName: "Database"), symbol: "face.smiling", identifier: DatabaseAccessibilityID.optionsIcon) { path.push(.icon) }
      }
      .disabled(model.isLocked)
      Section {
        PanelLink(
          title: Text("Properties", tableName: "Database"), value: Text("\(snapshot.columns.count) shown", tableName: "Database"), symbol: "list.bullet.rectangle",
          identifier: DatabaseAccessibilityID.optionsProperties
        ) { path.push(.properties) }
        PanelLink(
          title: Text("Filters", tableName: "Database"), value: count(view.filter?.conditions.count ?? 0), symbol: "line.3.horizontal.decrease",
          identifier: DatabaseAccessibilityID.optionsFilter
        ) { path.push(.filter) }
        PanelLink(
          title: Text("Sort", tableName: "Database"), value: count(view.sorts.count), symbol: "arrow.up.arrow.down", identifier: DatabaseAccessibilityID.optionsSort
        ) { path.push(.sort) }
        if snapshot.layout.groupsRows {
          PanelLink(
            title: Text("Groups", tableName: "Database"), value: snapshot.grouping.flatMap { snapshot.field($0.field) }.map { Text(verbatim: DatabaseWords.name(of: $0)) },
            symbol: "rectangle.3.group", identifier: DatabaseAccessibilityID.optionsGroup
          ) { path.push(.group) }
        }
      }
      Section {
        PanelLink(title: Text("Row Templates", tableName: "Database"), symbol: "doc.on.doc", identifier: DatabaseAccessibilityID.optionsTemplates) {
          path.push(.templates)
        }
        Toggle(isOn: Binding(get: { model.isLocked }, set: { model.setLocked($0) })) {
          Label {
            Text("Lock Views and Properties", tableName: "Database")
          } icon: {
            Image(systemName: "lock").foregroundStyle(ShadowColor.textSecondary)
          }
        }
        .accessibilityIdentifier(DatabaseAccessibilityID.optionsLock)
      } footer: {
        PanelNote(Text("Rows and their values can still be changed while a database is locked.", tableName: "Database"))
      }
      Section {
        PanelAction(title: Text("Duplicate View", tableName: "Database"), symbol: "plus.square.on.square", identifier: DatabaseAccessibilityID.optionsDuplicateView) {
          model.duplicateView(view.id)
        }
        if snapshot.views.count > 1 {
          PanelAction(title: Text("Delete View", tableName: "Database"), symbol: "trash", identifier: DatabaseAccessibilityID.optionsDeleteView, role: .destructive) {
            model.deleteView(view)
          }
        }
      }
      .disabled(model.isLocked)
    }
    .panelForm()
  }

  private func count(_ number: Int) -> Text? { number == 0 ? nil : Text(verbatim: number.formatted()) }
}

extension ViewLayout {
  /// A calendar places rows by their day and nothing else.
  var groupsRows: Bool { self != .calendar }
}

/// The views as a list, for a window too narrow for tabs, and to put them in order.
struct ViewsPage: View {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot
  @Environment(PanelPath.self) private var path

  var body: some View {
    let ids = snapshot.views.map(\.id)
    List {
      ForEach(snapshot.views) { view in
        HStack(spacing: Spacing.space1) {
          Button {
            model.show(view.id)
          } label: {
            HStack(spacing: Spacing.space2) {
              ViewIcon(view: view)
              Text(verbatim: DatabaseWords.name(of: view)).lineLimit(1)
              Spacer(minLength: 0)
              if view.id == model.view?.id { Image(systemName: "checkmark").foregroundStyle(ShadowColor.accentText) }
            }
            .frame(minHeight: IconButton.side)
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityAddTraits(view.id == model.view?.id ? .isSelected : [])
          .accessibilityIdentifier(DatabaseAccessibilityID.view(RowKey.make(view.id.uuid)))
          if !model.isLocked {
            Menu {
              ViewMenuItems(model: model, view: view, ids: ids)
            } label: {
              DatabaseMoreLabel(title: Text("Options for \(DatabaseWords.name(of: view))", tableName: "Database"))
            }
            .databaseMenu()
            .accessibilityIdentifier(DatabaseAccessibilityID.viewMenu(RowKey.make(view.id.uuid)))
          }
        }
        .panelRow()
      }
      .onMove { offsets, destination in
        guard let move = ListStep.spot(moving: offsets, to: destination, in: ids) else { return }
        model.configure { writes in try await writes.moveView(move.id, to: move.spot) }
      }
      .moveDisabled(model.isLocked)
      if !model.isLocked {
        AddViewMenu(model: model) {
          Label(title: { Text("Add View", tableName: "Database") }, icon: { Image(systemName: "plus") })
            .foregroundStyle(ShadowColor.accentText)
            .frame(minHeight: IconButton.side)
        }
        .panelRow()
      }
    }
    .listStyle(.plain)
    .scrollContentBackground(.hidden)
  }
}

struct ViewIcon: View {
  let view: ViewRecord

  var body: some View {
    if let icon = view.options.icon {
      PageIconView(icon: icon, variant: .database, side: Spacing.space4)
    } else {
      Image(systemName: DatabaseWords.symbol(of: view.layout.known ?? .table)).imageScale(.small).frame(width: Spacing.space4).accessibilityHidden(true)
    }
  }
}

/// Without an icon of its own a view shows the symbol of its layout.
struct ViewIconPage: View {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot

  var body: some View {
    IconPicker(selection: Binding(get: { (model.view ?? snapshot.view).options.icon }, set: { icon in model.editOptions { $0.icon = icon } }))
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .disabled(model.isLocked)
  }
}

/// The layouts a new view can start with.
struct AddViewMenu<MenuLabel: View>: View {
  let model: DatabaseModel
  @ViewBuilder let label: MenuLabel

  var body: some View {
    Menu {
      ForEach(ViewLayout.allCases, id: \.self) { layout in
        Button {
          model.addView(layout)
        } label: {
          Label(title: { Text(DatabaseWords.name(of: layout)) }, icon: { Image(systemName: DatabaseWords.symbol(of: layout)) })
        }
        .accessibilityIdentifier(DatabaseAccessibilityID.addLayout(layout.rawValue))
      }
    } label: {
      label
    }
    .databaseMenu()
    .accessibilityIdentifier(DatabaseAccessibilityID.addView)
  }
}

/// What can be done with a view, but for what needs a field to type in.
struct ViewMenuItems: View {
  let model: DatabaseModel
  let view: ViewRecord
  let ids: [ViewID]

  var body: some View {
    Button {
      model.duplicateView(view.id)
    } label: {
      Label(title: { Text("Duplicate", tableName: "Database") }, icon: { Image(systemName: "plus.square.on.square") })
    }
    .accessibilityIdentifier(DatabaseAccessibilityID.viewDuplicate)
    Button {
      model.moveView(view.id, by: -1)
    } label: {
      Label(title: { Text("Move Left", tableName: "Database") }, icon: { Image(systemName: "arrow.left") })
    }
    .disabled(ids.first == view.id)
    .accessibilityIdentifier(DatabaseAccessibilityID.viewLeft)
    Button {
      model.moveView(view.id, by: 1)
    } label: {
      Label(title: { Text("Move Right", tableName: "Database") }, icon: { Image(systemName: "arrow.right") })
    }
    .disabled(ids.last == view.id)
    .accessibilityIdentifier(DatabaseAccessibilityID.viewRight)
    if ids.count > 1 {
      Button(role: .destructive) {
        model.deleteView(view)
      } label: {
        Label(title: { Text("Delete", tableName: "Database") }, icon: { Image(systemName: "trash") })
      }
      .accessibilityIdentifier(DatabaseAccessibilityID.viewDelete)
    }
  }
}

/// The layout of the view and what belongs to that layout alone.
struct LayoutPage: View {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot

  var body: some View {
    let options = (model.view ?? snapshot.view).options
    Form {
      Section {
        LayoutPicker(selection: snapshot.layout) { layout in
          guard let view = model.view?.id else { return }
          model.configure { writes in try await writes.setLayout(layout, of: view) }
        }
      }
      Section {
        switch snapshot.layout {
        case .table, .list: wraps(options)
        case .board, .gallery:
          size(options)
          preview(options)
          if options.preview != .none { fits(options) }
          wraps(options)
        case .calendar:
          date(Text("Date", tableName: "Database"), DatabaseAccessibilityID.layoutDate, snapshot.dateField) { options, field in options.dateField = field }
          weekStart
        case .timeline:
          date(Text("Start", tableName: "Database"), DatabaseAccessibilityID.layoutDate, snapshot.dateField) { options, field in options.dateField = field }
          end
          scale(options)
          sharesLanes(options)
          weekStart
        }
      }
    }
    .panelForm()
    .disabled(model.isLocked)
  }

  private func wraps(_ options: ViewOptions) -> some View {
    Toggle(isOn: Binding(get: { options.wrapsCells }, set: { wraps in model.editOptions { $0.wrapsCells = wraps } })) {
      Text("Wrap Long Values", tableName: "Database")
    }
    .accessibilityIdentifier(DatabaseAccessibilityID.layoutWraps)
  }

  private func fits(_ options: ViewOptions) -> some View {
    Toggle(isOn: Binding(get: { options.fitsPictures }, set: { fits in model.editOptions { $0.fitsPictures = fits } })) {
      Text("Show Whole Pictures", tableName: "Database")
    }
    .accessibilityIdentifier(DatabaseAccessibilityID.layoutFits)
  }

  private func sharesLanes(_ options: ViewOptions) -> some View {
    Toggle(isOn: Binding(get: { options.sharesLanes }, set: { shares in model.editOptions { $0.sharesLanes = shares } })) {
      Text("Rows Share Lines", tableName: "Database")
    }
    .accessibilityIdentifier(DatabaseAccessibilityID.layoutSharedLines)
  }

  private func size(_ options: ViewOptions) -> some View {
    Picker(selection: Binding(get: { options.cardSize }, set: { size in model.editOptions { $0.cardSize = size } })) {
      ForEach(CardSize.allCases, id: \.self) { Text(DatabaseWords.name(of: $0)).tag($0) }
    } label: {
      Text("Card Size", tableName: "Database")
    }
    .accessibilityIdentifier(DatabaseAccessibilityID.layoutCardSize)
  }

  private func preview(_ options: ViewOptions) -> some View {
    let files = snapshot.fields.compactMap { field -> (PropertyID, String)? in
      guard case .property(let id) = field.key, field.form.type == .files else { return nil }
      return (id, DatabaseWords.name(of: field))
    }
    return Picker(selection: Binding(get: { options.preview }, set: { preview in model.editOptions { $0.preview = preview } })) {
      Text("None", tableName: "Database").tag(CardPreview.none)
      Text("Page Cover", tableName: "Database").tag(CardPreview.cover)
      Text("Page Content", tableName: "Database").tag(CardPreview.content)
      ForEach(files, id: \.0) { id, name in Text(verbatim: name).tag(CardPreview.files(id)) }
      if case .files(let gone) = options.preview, !files.contains(where: { $0.0 == gone }) { Text("Deleted property", tableName: "Database").tag(options.preview) }
    } label: {
      Text("Card Picture", tableName: "Database")
    }
    .accessibilityIdentifier(DatabaseAccessibilityID.layoutPreview)
  }

  private var dates: [DatabaseField] { snapshot.fields.filter { $0.shape == .date } }

  private func date(_ title: Text, _ identifier: String, _ chosen: FieldKey, _ set: @escaping @Sendable (inout ViewOptions, FieldKey) -> Void) -> some View {
    Picker(selection: Binding(get: { chosen }, set: { field in model.editOptions { set(&$0, field) } })) {
      ForEach(dates) { Text(verbatim: DatabaseWords.name(of: $0)).tag($0.key) }
      if !dates.contains(where: { $0.key == chosen }) { Text("Deleted property", tableName: "Database").tag(chosen) }
    } label: {
      title
    }
    .accessibilityIdentifier(identifier)
  }

  /// Without a property of its own a bar ends where its date's range does.
  private var end: some View {
    Picker(selection: Binding(get: { snapshot.endField }, set: { field in model.editOptions { $0.endField = field } })) {
      Text("End of the Range", tableName: "Database").tag(FieldKey?.none)
      ForEach(dates.filter { $0.key != snapshot.dateField }) { Text(verbatim: DatabaseWords.name(of: $0)).tag(FieldKey?.some($0.key)) }
    } label: {
      Text("End", tableName: "Database")
    }
    .accessibilityIdentifier(DatabaseAccessibilityID.layoutEnd)
  }

  private func scale(_ options: ViewOptions) -> some View {
    Picker(selection: Binding(get: { options.timelineScale }, set: { scale in model.editOptions { $0.timelineScale = scale } })) {
      ForEach(TimelineScale.allCases, id: \.self) { Text(DatabaseWords.name(of: $0)).tag($0) }
    } label: {
      Text("Scale", tableName: "Database")
    }
    .accessibilityIdentifier(DatabaseAccessibilityID.layoutScale)
  }

  private var weekStart: some View {
    let names = Calendar.autoupdatingCurrent.standaloneWeekdaySymbols
    return Picker(selection: Binding(get: { model.firstWeekday }, set: { model.setWeekStart($0) })) {
      // The system names days from Sunday; the workspace counts them from Monday.
      ForEach(1...7, id: \.self) { day in Text(verbatim: names.indices.contains(day % 7) ? names[day % 7] : day.formatted()).tag(day) }
    } label: {
      Text("Weeks Start On", tableName: "Database")
    }
    .accessibilityIdentifier(DatabaseAccessibilityID.layoutWeekStart)
  }
}

struct LayoutPicker: View {
  let selection: ViewLayout?
  let choose: (ViewLayout) -> Void

  var body: some View {
    LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: Spacing.space2)], spacing: Spacing.space2) {
      ForEach(ViewLayout.allCases, id: \.self) { layout in
        let isSelected = layout == selection
        Button {
          choose(layout)
        } label: {
          VStack(spacing: Spacing.space1) {
            Image(systemName: DatabaseWords.symbol(of: layout)).imageScale(.large)
            Text(DatabaseWords.name(of: layout)).shadowFont(.footnote).lineLimit(1).minimumScaleFactor(0.8)
          }
          .foregroundStyle(isSelected ? ShadowColor.accentText : ShadowColor.textPrimary)
          .frame(maxWidth: .infinity, minHeight: 56)
          .background(isSelected ? ShadowColor.accentSoft : ShadowColor.surfaceWell, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(DatabaseAccessibilityID.layoutChoice(layout.rawValue))
      }
    }
  }
}

struct SortPage: View {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot

  var body: some View {
    let sorts = model.view?.sorts ?? []
    List {
      if sorts.isEmpty {
        PanelNote(Text("Rows are in your own order. The first property you add here decides, the next ones settle what is equal.", tableName: "Database"))
          .padding(.vertical, Spacing.space2)
          .panelRow()
      }
      ForEach(Array(sorts.enumerated()), id: \.element.field) { index, sort in
        row(sort, at: index, of: sorts).panelRow()
      }
      .onMove { offsets, destination in
        var sorts = sorts
        sorts.move(fromOffsets: offsets, toOffset: destination)
        model.setSorts(sorts)
      }
      .moveDisabled(model.isLocked)
      add(sorts).panelRow()
    }
    .listStyle(.plain)
    .scrollContentBackground(.hidden)
    .disabled(model.isLocked)
  }

  private func row(_ sort: SortRule, at index: Int, of sorts: [SortRule]) -> some View {
    let field = snapshot.field(sort.field)
    let key = RowKey.make(sort.field.text)
    return HStack(spacing: Spacing.space2) {
      Text(verbatim: field.map(DatabaseWords.name) ?? String(localized: "Deleted property", table: "Database")).lineLimit(1)
      Spacer(minLength: Spacing.space2)
      Picker(selection: Binding(get: { sort.isAscending }, set: { set($0, at: index, of: sorts) })) {
        Text(SortWords.name(ascending: true, for: field)).tag(true)
        Text(SortWords.name(ascending: false, for: field)).tag(false)
      } label: {
        Text("Direction", tableName: "Database")
      }
      .labelsHidden()
      .fixedSize()
      .accessibilityIdentifier(DatabaseAccessibilityID.sortDirection(key))
      Menu {
        MoveMenuItems(
          canMoveUp: index > 0, canMoveDown: index < sorts.count - 1, upIdentifier: DatabaseAccessibilityID.sortUp, downIdentifier: DatabaseAccessibilityID.sortDown
        ) { step in
          var sorts = sorts
          sorts.swapAt(index, index + step)
          model.setSorts(sorts)
        }
        Button(role: .destructive) {
          model.setSorts(sorts.filter { $0.field != sort.field })
        } label: {
          Label(title: { Text("Remove", tableName: "Database") }, icon: { Image(systemName: "minus.circle") })
        }
        .accessibilityIdentifier(DatabaseAccessibilityID.sortRemove)
      } label: {
        DatabaseMoreLabel(title: Text("Sort Options", tableName: "Database"))
      }
      .databaseMenu()
      .accessibilityIdentifier(DatabaseAccessibilityID.sortMenu(key))
    }
    .frame(minHeight: IconButton.side)
  }

  private func add(_ sorts: [SortRule]) -> some View {
    Menu {
      ForEach(snapshot.filterFields.filter { field in !sorts.contains { $0.field == field.key } }) { field in
        Button {
          model.setSorts(sorts + [SortRule(field.key, ascending: true)])
        } label: {
          Label(title: { Text(verbatim: DatabaseWords.name(of: field)) }, icon: { Image(systemName: DatabaseWords.symbol(of: field.form)) })
        }
        .accessibilityIdentifier(DatabaseAccessibilityID.sortField(RowKey.make(field.key.text)))
      }
    } label: {
      Label(title: { Text("Add Sort", tableName: "Database") }, icon: { Image(systemName: "plus") })
        .foregroundStyle(ShadowColor.accentText)
        .frame(minHeight: IconButton.side)
        .contentShape(Rectangle())
    }
    .databaseMenu()
    .accessibilityIdentifier(DatabaseAccessibilityID.sortAdd)
  }

  private func set(_ ascending: Bool, at index: Int, of sorts: [SortRule]) {
    var sorts = sorts
    sorts[index].isAscending = ascending
    model.setSorts(sorts)
  }
}

nonisolated enum SortWords {
  static func name(ascending: Bool, for field: DatabaseField?) -> LocalizedStringResource {
    switch field?.shape {
    case .date: ascending ? LocalizedStringResource("Earliest First", table: "Database") : LocalizedStringResource("Latest First", table: "Database")
    case .number: ascending ? LocalizedStringResource("Smallest First", table: "Database") : LocalizedStringResource("Largest First", table: "Database")
    case .flag: ascending ? LocalizedStringResource("Unchecked First", table: "Database") : LocalizedStringResource("Checked First", table: "Database")
    case .options: ascending ? LocalizedStringResource("First Option First", table: "Database") : LocalizedStringResource("Last Option First", table: "Database")
    default: ascending ? LocalizedStringResource("A to Z", table: "Database") : LocalizedStringResource("Z to A", table: "Database")
    }
  }
}

struct GroupPage: View {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot

  var body: some View {
    let rule = snapshot.grouping
    let field = rule.flatMap { snapshot.field($0.field) }
    Form {
      Section {
        Picker(selection: Binding(get: { rule?.field }, set: setField)) {
          if snapshot.layout != .board || rule == nil { Text("None", tableName: "Database").tag(FieldKey?.none) }
          ForEach(snapshot.groupFields) { Text(verbatim: DatabaseWords.name(of: $0)).tag(FieldKey?.some($0.key)) }
          if let rule, !snapshot.groupFields.contains(where: { $0.key == rule.field }) {
            Text(verbatim: field.map(DatabaseWords.name) ?? String(localized: "Deleted property", table: "Database")).tag(FieldKey?.some(rule.field))
          }
        } label: {
          Text("Group By", tableName: "Database")
        }
        .accessibilityIdentifier(DatabaseAccessibilityID.groupField)
        if let rule {
          if field?.shape == .date {
            Picker(selection: Binding(get: { rule.granularity }, set: { granularity in edit(rule) { $0.granularity = granularity } })) {
              ForEach(DateGranularity.allCases, id: \.self) { Text(DatabaseWords.name(of: $0)).tag($0) }
            } label: {
              Text("By", tableName: "Database")
            }
            .accessibilityIdentifier(DatabaseAccessibilityID.groupGranularity)
          }
          if field?.form.type == .status {
            Toggle(isOn: Binding(get: { snapshot.view.options.groupsByStatus }, set: { whole in model.editOptions { $0.groupsByStatus = whole } })) {
              Text("Only To do, In progress and Done", tableName: "Database")
            }
            .accessibilityIdentifier(DatabaseAccessibilityID.groupStatusParts)
          }
          Toggle(isOn: Binding(get: { rule.hidesEmpty }, set: { hides in edit(rule) { $0.hidesEmpty = hides } })) { Text("Hide Empty Groups", tableName: "Database") }
            .accessibilityIdentifier(DatabaseAccessibilityID.groupHidesEmpty)
        }
      }
      if rule != nil, !snapshot.groups.isEmpty { groups }
    }
    .panelForm()
    .disabled(model.isLocked)
  }

  private var groups: some View {
    Section {
      ForEach(snapshot.groups.prefix(Self.listed)) { group in
        Toggle(isOn: Binding(get: { !group.isHidden }, set: { hide([group.key], !$0) })) {
          HStack(spacing: Spacing.space2) {
            if let color = snapshot.color(of: group.key) { Circle().fill(FolioPalette.hue(color)).frame(width: Spacing.space2, height: Spacing.space2) }
            Text(verbatim: DatabaseWords.title(of: group.key, in: snapshot)).lineLimit(1)
            Spacer(minLength: 0)
            Text(verbatim: group.rows.count.formatted()).foregroundStyle(ShadowColor.textSecondary)
          }
        }
        .accessibilityIdentifier(DatabaseAccessibilityID.groupVisible(RowKey.make(group.key.text)))
      }
    } header: {
      HStack {
        PanelHeading(snapshot.layout == .board ? Text("Columns shown", tableName: "Database") : Text("Groups shown open", tableName: "Database"))
        Spacer()
        let isAnyHidden = snapshot.groups.contains(where: \.isHidden)
        Button {
          hide(snapshot.groups.map(\.key), !isAnyHidden)
        } label: {
          isAnyHidden ? Text("Show All", tableName: "Database") : Text("Hide All", tableName: "Database")
        }
        .buttonStyle(.shadowPlain)
        .controlSize(.small)
        .accessibilityIdentifier(DatabaseAccessibilityID.groupAll)
      }
    }
  }

  private static let listed = 100

  private func hide(_ groups: [RowGroup.Key], _ hidden: Bool) {
    guard let view = model.view?.id else { return }
    model.configure { writes in try await writes.setGroups(groups, hidden: hidden, of: view) }
  }

  /// Which groups are hidden belongs to the field they were made by.
  private func setField(_ field: FieldKey?) {
    guard let view = model.view?.id, field != snapshot.grouping?.field else { return }
    let rule = field.map { GroupingRule($0, granularity: snapshot.grouping?.granularity ?? .month, hidesEmpty: snapshot.grouping?.hidesEmpty ?? false) }
    model.configure { writes in try await writes.setGrouping(rule, of: view) }
  }

  private func edit(_ rule: GroupingRule, _ change: (inout GroupingRule) -> Void) {
    guard let view = model.view?.id else { return }
    var rule = rule
    change(&rule)
    model.configure { [rule] writes in try await writes.setGrouping(rule, of: view) }
  }
}

extension DatabaseSnapshot {
  /// Groups by title would hold one row each.
  var groupFields: [DatabaseField] { filterFields.filter { $0.key != .title && $0.shape != .files && $0.shape != .unknown } }
}
