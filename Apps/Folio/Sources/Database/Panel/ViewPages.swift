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
    let newer = NewerParts(of: view)
    Form {
      if !newer.parts.isEmpty { Section { NewerNote(consequence: Text("Until then the view works without it.", tableName: "Database")) } }
      Section {
        PanelNameField(
          title: Text(DatabaseWords.name(of: view.layout)), name: view.name, identifier: DatabaseAccessibilityID.viewName, allowsEmpty: true
        ) { name in model.configure { writes in try await writes.renameView(view.id, to: name) } }
        PanelLink(
          title: Text("Layout", tableName: "Database"), value: newer.value(.layout, or: Text(DatabaseWords.name(of: view.layout))), symbol: DatabaseWords.symbol(of: view.layout),
          identifier: DatabaseAccessibilityID.optionsLayout
        ) { path.push(.layout) }
        PanelLink(
          title: Text("Icon", tableName: "Database"), value: newer.value(.icon, or: nil), symbol: "face.smiling", identifier: DatabaseAccessibilityID.optionsIcon
        ) { path.push(.icon) }
      }
      .disabled(model.isLocked)
      Section {
        PanelLink(
          title: Text("Properties", tableName: "Database"), value: newer.value(.properties, or: Text("\(snapshot.columns.count) shown", tableName: "Database")),
          symbol: "list.bullet.rectangle", identifier: DatabaseAccessibilityID.optionsProperties
        ) { path.push(.properties) }
        PanelLink(
          title: Text("Filters", tableName: "Database"), value: newer.value(.filters, or: count(view.filter?.conditions.count ?? 0)), symbol: "line.3.horizontal.decrease",
          identifier: DatabaseAccessibilityID.optionsFilter
        ) { path.push(.filter) }
        PanelLink(
          title: Text("Sort", tableName: "Database"), value: newer.value(.sorts, or: count(view.sorts.count)), symbol: "arrow.up.arrow.down",
          identifier: DatabaseAccessibilityID.optionsSort
        ) { path.push(.sort) }
        if snapshot.layout.groupsRows {
          PanelLink(
            title: Text("Groups", tableName: "Database"),
            value: newer.value(.groups, or: snapshot.grouping.flatMap { snapshot.field($0.field) }.map { Text(verbatim: DatabaseWords.name(of: $0)) }),
            symbol: "rectangle.3.group", identifier: DatabaseAccessibilityID.optionsGroup
          ) { path.push(.group) }
        }
      }
      Section {
        PanelLink(title: Text("Row Templates", tableName: "Database"), symbol: "doc.on.doc", identifier: DatabaseAccessibilityID.optionsTemplates) {
          path.push(.templates)
        }
        PanelLink(title: Text("Recently Deleted", tableName: "Database"), symbol: "trash", identifier: DatabaseAccessibilityID.optionsDeleted) { path.push(.deleted) }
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

nonisolated extension ViewLayout {
  /// A calendar places rows by their day and nothing else.
  var groupsRows: Bool { self != .calendar }
  /// Whether each column has a place for what its values add up to.
  var calculates: Bool { self == .table || self == .board }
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
              ViewMenuItems(model: model, view: view, ids: ids).shadowMenuContent()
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
      Image(systemName: view.options.hasUnknownIcon ? NewerVersion.symbol : DatabaseWords.symbol(of: view.layout))
        .imageScale(.small)
        .frame(width: Spacing.space4)
        .accessibilityHidden(true)
    }
  }
}

/// Without an icon of its own a view shows the symbol of its layout.
struct ViewIconPage: View {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot

  var body: some View {
    let options = (model.view ?? snapshot.view).options
    IconPicker(selection: Binding(get: { options.icon }, set: { icon in model.editOptions { $0.icon = icon } }), isNewer: options.hasUnknownIcon)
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
      .shadowMenuContent()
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
    let view = model.view ?? snapshot.view
    let options = view.options
    Form {
      Section {
        LayoutPicker(selection: view.layout.known) { layout in model.setLayout(layout) }
      } footer: {
        if view.layout.known == nil { NewerNote(consequence: Text("Until then this view shows as a table.", tableName: "Database")) }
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
          date(Text("Date", tableName: "Database"), options)
          weekStart
        case .timeline:
          date(Text("Start", tableName: "Database"), options)
          end(options)
          scale(options)
          sharesLanes(options)
          weekStart
        }
      } footer: {
        if NewerParts.settings(of: options, in: snapshot.layout) { NewerNote() }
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
    Picker(selection: Binding(options.cardSize, isNewer: options.hasUnknownCardSize) { size in model.editOptions { $0.cardSize = size } }) {
      StoredPick<CardSize>.line(options.hasUnknownCardSize)
      ForEach(CardSize.allCases, id: \.self) { Text(DatabaseWords.name(of: $0)).tag(StoredPick.known($0)) }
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
    return Picker(selection: Binding(options.preview, isNewer: options.hasUnknownPreview) { preview in model.editOptions { $0.preview = preview } }) {
      StoredPick<CardPreview>.line(options.hasUnknownPreview)
      Text("None", tableName: "Database").tag(StoredPick.known(CardPreview.none))
      Text("Page Cover", tableName: "Database").tag(StoredPick.known(CardPreview.cover))
      Text("Page Content", tableName: "Database").tag(StoredPick.known(CardPreview.content))
      ForEach(files, id: \.0) { id, name in Text(verbatim: name).tag(StoredPick.known(CardPreview.files(id))) }
      if case .files(let gone) = options.preview, !files.contains(where: { $0.0 == gone }) {
        Text("Deleted property", tableName: "Database").tag(StoredPick.known(options.preview))
      }
    } label: {
      Text("Card Picture", tableName: "Database")
    }
    .accessibilityIdentifier(DatabaseAccessibilityID.layoutPreview)
  }

  private var dates: [DatabaseField] { snapshot.fields.filter { $0.shape == .date } }

  private func date(_ title: Text, _ options: ViewOptions) -> some View {
    let (chosen, isNewer) = (snapshot.dateField, options.dateField?.isUnknown == true)
    return Picker(selection: Binding(chosen, isNewer: isNewer) { field in model.editOptions { $0.dateField = field } }) {
      StoredPick<FieldKey>.line(isNewer)
      ForEach(dates) { Text(verbatim: DatabaseWords.name(of: $0)).tag(StoredPick.known($0.key)) }
      if !dates.contains(where: { $0.key == chosen }) { Text("Deleted property", tableName: "Database").tag(StoredPick.known(chosen)) }
    } label: {
      title
    }
    .accessibilityIdentifier(DatabaseAccessibilityID.layoutDate)
  }

  /// Without a property of its own a bar ends where its date's range does.
  private func end(_ options: ViewOptions) -> some View {
    let isNewer = options.endField?.isUnknown == true
    return Picker(selection: Binding(snapshot.endField, isNewer: isNewer) { field in model.editOptions { $0.endField = field } }) {
      StoredPick<FieldKey?>.line(isNewer)
      Text("End of the Range", tableName: "Database").tag(StoredPick<FieldKey?>.known(nil))
      ForEach(dates.filter { $0.key != snapshot.dateField }) { Text(verbatim: DatabaseWords.name(of: $0)).tag(StoredPick<FieldKey?>.known($0.key)) }
    } label: {
      Text("End", tableName: "Database")
    }
    .accessibilityIdentifier(DatabaseAccessibilityID.layoutEnd)
  }

  private func scale(_ options: ViewOptions) -> some View {
    Picker(selection: Binding(options.timelineScale, isNewer: options.hasUnknownTimelineScale) { scale in model.editOptions { $0.timelineScale = scale } }) {
      StoredPick<TimelineScale>.line(options.hasUnknownTimelineScale)
      ForEach(TimelineScale.allCases, id: \.self) { Text(DatabaseWords.name(of: $0)).tag(StoredPick.known($0)) }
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
      if sorts.contains(where: \.field.isUnknown) { NewerNote().padding(.vertical, Spacing.space2).panelRow() }
    }
    .listStyle(.plain)
    .scrollContentBackground(.hidden)
    .disabled(model.isLocked)
  }

  private func row(_ sort: SortRule, at index: Int, of sorts: [SortRule]) -> some View {
    let field = snapshot.field(sort.field)
    let key = RowKey.make(sort.field.text)
    return HStack(spacing: Spacing.space2) {
      Text(verbatim: DatabaseWords.name(of: sort.field, in: snapshot)).lineLimit(1).foregroundStyle(sort.field.isUnknown ? ShadowColor.textSecondary : ShadowColor.textPrimary)
      Spacer(minLength: Spacing.space2)
      if !sort.field.isUnknown {
        Picker(selection: Binding(get: { sort.isAscending }, set: { set($0, at: index, of: sorts) })) {
          Text(SortWords.name(ascending: true, for: field)).tag(true)
          Text(SortWords.name(ascending: false, for: field)).tag(false)
        } label: {
          Text("Direction", tableName: "Database")
        }
        .labelsHidden()
        .fixedSize()
        .accessibilityIdentifier(DatabaseAccessibilityID.sortDirection(key))
      }
      Menu {
        Group {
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
        }
        .shadowMenuContent()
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
      .shadowMenuContent()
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
    let isNewer = (model.view ?? snapshot.view).grouping?.field.isUnknown == true
    let rule = isNewer ? nil : snapshot.grouping
    let field = rule.flatMap { snapshot.field($0.field) }
    Form {
      Section {
        Picker(selection: Binding(rule?.field, isNewer: isNewer) { model.setGrouping(by: $0) }) {
          StoredPick<FieldKey?>.line(isNewer)
          if snapshot.layout != .board || snapshot.grouping == nil { Text("None", tableName: "Database").tag(StoredPick<FieldKey?>.known(nil)) }
          ForEach(snapshot.groupFields) { Text(verbatim: DatabaseWords.name(of: $0)).tag(StoredPick<FieldKey?>.known($0.key)) }
          if let rule, !snapshot.groupFields.contains(where: { $0.key == rule.field }) {
            Text(verbatim: DatabaseWords.name(of: rule.field, in: snapshot)).tag(StoredPick<FieldKey?>.known(rule.field))
          }
        } label: {
          Text("Group By", tableName: "Database")
        }
        .accessibilityIdentifier(DatabaseAccessibilityID.groupField)
        if let rule {
          if field?.shape == .date {
            Picker(selection: Binding(rule.granularity, isNewer: rule.hasUnknownGranularity) { granularity in model.editGrouping { $0.setGranularity(granularity) } }) {
              StoredPick<DateGranularity>.line(rule.hasUnknownGranularity)
              ForEach(DateGranularity.allCases, id: \.self) { Text(DatabaseWords.name(of: $0)).tag(StoredPick.known($0)) }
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
          Toggle(isOn: Binding(get: { rule.hidesEmpty }, set: { hides in model.editGrouping { $0.hidesEmpty = hides } })) { Text("Hide Empty Groups", tableName: "Database") }
            .accessibilityIdentifier(DatabaseAccessibilityID.groupHidesEmpty)
        }
      } footer: {
        if isNewer { NewerNote(consequence: meanwhile) } else if field?.shape == .date, rule?.hasUnknownGranularity == true { NewerNote() }
      }
      if !snapshot.groups.isEmpty { groups }
    }
    .panelForm()
    .disabled(model.isLocked)
  }

  private var meanwhile: Text {
    guard let field = snapshot.grouping.flatMap({ snapshot.field($0.field) }) else { return Text("Until then the rows are in no groups.", tableName: "Database") }
    return Text("Until then the rows are grouped by “\(DatabaseWords.name(of: field))”.", tableName: "Database")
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
}

extension DatabaseSnapshot {
  var groupFields: [DatabaseField] { filterFields.filter(\.isGroupable) }
}
