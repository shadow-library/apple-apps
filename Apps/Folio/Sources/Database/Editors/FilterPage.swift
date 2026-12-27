import FolioCore
import ShadowDesignSystem
import SwiftUI

struct FilterPage: View {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot
  let editing: FilterEditing

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space5) {
        section(.view, Text("Saved with the view", tableName: "Database"))
          .disabled(model.isLocked)
        section(.trial, Text("Just for now", tableName: "Database"))
      }
      .padding(Spacing.space4)
    }
    .scrollBounceBehavior(.basedOnSize)
    .onChange(of: snapshot) { editing.follow() }
    .onAppear { editing.follow() }
  }

  private func section(_ scope: FilterEditing.Scope, _ title: Text) -> some View {
    let draft = editing[scope]
    return VStack(alignment: .leading, spacing: Spacing.space2) {
      HStack {
        PanelHeading(title)
        Spacer(minLength: Spacing.space2)
        if draft.canClear {
          Button {
            editing.edit(scope) { $0.clear() }
          } label: {
            Text("Remove All", tableName: "Database")
          }
          .buttonStyle(.shadowPlain)
          .controlSize(.small)
          .accessibilityIdentifier(DatabaseAccessibilityID.filterClear(scope == .view ? "view" : "trial"))
        }
      }
      if draft.isEmpty {
        PanelNote(
          scope == .view
            ? Text("Every window and device shows the rows that match.", tableName: "Database")
            : Text("Only this window shows the rows that match, until you leave the page.", tableName: "Database"))
      }
      FilterGroupView(group: draft.root, id: nil, depth: 1, scope: scope, snapshot: snapshot, editing: editing, today: model.today)
      if draft.node?.holdsUnknown == true { NewerNote(consequence: Text("Until then the filter works without it.", tableName: "Database")) }
      if scope == .trial, !draft.isEmpty, !model.isLocked {
        PanelAction(title: Text("Save to View", tableName: "Database"), symbol: "tray.and.arrow.down", identifier: DatabaseAccessibilityID.filterKeep) {
          editing.keepTrial()
        }
        .padding(.top, Spacing.space1)
      }
    }
  }
}

/// The conditions of one group, and the groups inside it.
struct FilterGroupView: View {
  let group: FilterDraft.Group
  /// Nil for the whole filter.
  let id: UUID?
  let depth: Int
  let scope: FilterEditing.Scope
  let snapshot: DatabaseSnapshot
  let editing: FilterEditing
  let today: CivilDate

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space3) {
      if group.items.count > 1 || id != nil { matching }
      ForEach(group.items) { item in
        switch item.content {
        case .condition(let condition):
          FilterConditionView(item: item.id, condition: condition, position: position(of: item.id), scope: scope, snapshot: snapshot, editing: editing, today: today)
        case .group(let inner):
          FilterGroupView(group: inner, id: item.id, depth: depth + 1, scope: scope, snapshot: snapshot, editing: editing, today: today)
            .padding(.leading, Spacing.space3)
            .overlay(alignment: .leading) { Capsule().fill(ShadowColor.borderStrong).frame(width: Spacing.space05) }
        case .kept:
          HStack {
            Label(title: { Text(NewerVersion.name) }, icon: { Image(systemName: NewerVersion.symbol) }).foregroundStyle(ShadowColor.textSecondary)
            Spacer(minLength: 0)
            IconButton(title: Text("Remove", tableName: "Database"), systemImage: "xmark", identifier: DatabaseAccessibilityID.filterRemoveKept(RowKey.make(item.id))) {
              editing.edit(scope) { $0.remove(item.id) }
            }
          }
        }
      }
      adding
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .contain)
  }

  private var key: String { id.map { RowKey.make($0) } ?? (scope == .view ? "view" : "trial") }

  private var matching: some View {
    HStack(spacing: Spacing.space2) {
      Picker(selection: Binding(get: { group.matchesAll }, set: { all in editing.edit(scope) { $0.setMatchesAll(all, of: id) } })) {
        Text("All of these", tableName: "Database").tag(true)
        Text("Any of these", tableName: "Database").tag(false)
      } label: {
        Text("Rows match", tableName: "Database")
      }
      .pickerStyle(.segmented)
      .labelsHidden()
      .accessibilityIdentifier(DatabaseAccessibilityID.filterMatching(key))
      if let id {
        IconButton(title: Text("Remove Group", tableName: "Database"), systemImage: "xmark", identifier: DatabaseAccessibilityID.filterRemoveGroup(key)) {
          editing.edit(scope) { $0.remove(id) }
        }
        .foregroundStyle(ShadowColor.textSecondary)
      }
    }
  }

  private var adding: some View {
    Menu {
      Group {
        ForEach(snapshot.filterFields) { field in
          Button {
            let condition = FilterDraft.newCondition(for: field)
            editing.edit(scope) { $0.add(condition, to: id) }
          } label: {
            Label(title: { Text(verbatim: DatabaseWords.name(of: field)) }, icon: { Image(systemName: DatabaseWords.symbol(of: field.form)) })
          }
          .accessibilityIdentifier(DatabaseAccessibilityID.filterField(RowKey.make(field.key.text)))
        }
        if depth < FilterNode.maximumDepth - 1, let first = snapshot.filterFields.first {
          Divider()
          Button {
            editing.edit(scope) { $0.addGroup(with: FilterDraft.newCondition(for: first), to: id) }
          } label: {
            Label(title: { Text("Group of Conditions", tableName: "Database") }, icon: { Image(systemName: "curlybraces") })
          }
          .accessibilityIdentifier(DatabaseAccessibilityID.filterAddGroup)
        }
      }
      .shadowMenuContent()
    } label: {
      Label(title: { Text("Add Condition", tableName: "Database") }, icon: { Image(systemName: "plus") })
        .foregroundStyle(ShadowColor.accentText)
        .frame(minHeight: IconButton.side)
        .contentShape(Rectangle())
    }
    .databaseMenu()
    .accessibilityIdentifier(DatabaseAccessibilityID.filterAdd(key))
  }

  private func position(of item: UUID) -> (index: Int, count: Int) { (group.items.firstIndex { $0.id == item } ?? 0, group.items.count) }
}

struct FilterConditionView: View {
  let item: UUID
  let condition: FilterCondition
  let position: (index: Int, count: Int)
  let scope: FilterEditing.Scope
  let snapshot: DatabaseSnapshot
  let editing: FilterEditing
  let today: CivilDate

  private var field: DatabaseField? { snapshot.field(condition.field) }
  /// Nil also for a property of a newer version, whose values nothing here can be compared with.
  private var comparedField: DatabaseField? { snapshot.filterFields.first { $0.key == condition.field } }
  private var key: String { RowKey.make(item) }

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space2) {
      HStack(spacing: Spacing.space2) {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: Spacing.space2) {
            fieldMenu
            if comparedField != nil { comparisonMenu }
          }
          VStack(alignment: .leading, spacing: Spacing.space1) {
            fieldMenu
            if comparedField != nil { comparisonMenu }
          }
        }
        Spacer(minLength: 0)
        more
      }
      if field != nil, comparedField == nil { NewerNote().padding(.bottom, Spacing.space1) }
      if let field = comparedField { FilterOperandView(item: item, condition: condition, field: field, snapshot: snapshot, editing: editing, today: today) }
    }
    .padding(.vertical, Spacing.space2)
    .padding(.leading, Spacing.space3)
    .padding(.trailing, Spacing.space1)
    .background(ShadowColor.surfaceWell, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
  }

  private var fieldMenu: some View {
    Menu {
      ForEach(snapshot.filterFields) { choice in
        ShadowMenuChoice(isSelected: choice.key == condition.field, identifier: DatabaseAccessibilityID.filterField(RowKey.make(choice.key.text))) {
          editing.edit(scope) { draft in
            draft.update(item) { ConditionChange.setField(choice.key, shape: choice.shape, offered: FilterOperator.offered(for: choice), of: &$0) }
          }
        } title: {
          Text(verbatim: DatabaseWords.name(of: choice))
        }
      }
      .shadowMenuContent()
    } label: {
      MenuValue(title: field.map { Text(verbatim: DatabaseWords.name(of: $0)) } ?? Text("Deleted property", tableName: "Database"), isStrong: true)
    }
    .databaseMenu()
    .accessibilityIdentifier(DatabaseAccessibilityID.filterFieldMenu(key))
  }

  private var comparisonMenu: some View {
    Menu {
      Group {
        if let field {
          ForEach(FilterOperator.offered(for: field), id: \.self) { choice in
            ShadowMenuChoice(isSelected: choice == condition.comparison, identifier: DatabaseAccessibilityID.filterComparison(choice.rawValue)) {
              editing.edit(scope) { draft in draft.update(item) { ConditionChange.setComparison(choice, shape: field.shape, of: &$0) } }
            } title: {
              Text(FilterWords.name(of: choice, for: field.shape))
            }
          }
        }
      }
      .shadowMenuContent()
    } label: {
      MenuValue(title: Text(FilterWords.name(of: condition.comparison, for: field?.shape ?? .unknown)))
    }
    .databaseMenu()
    .accessibilityIdentifier(DatabaseAccessibilityID.filterComparisonMenu(key))
  }

  private var more: some View {
    Menu {
      Group {
        MoveMenuItems(
          canMoveUp: position.index > 0, canMoveDown: position.index < position.count - 1, upIdentifier: DatabaseAccessibilityID.filterUp,
          downIdentifier: DatabaseAccessibilityID.filterDown
        ) { step in editing.edit(scope) { $0.move(item, by: step) } }
        Button {
          editing.edit(scope) { $0.duplicate(item) }
        } label: {
          Label(title: { Text("Duplicate", tableName: "Database") }, icon: { Image(systemName: "plus.square.on.square") })
        }
        .accessibilityIdentifier(DatabaseAccessibilityID.filterDuplicate)
        Button(role: .destructive) {
          editing.edit(scope) { $0.remove(item) }
        } label: {
          Label(title: { Text("Remove", tableName: "Database") }, icon: { Image(systemName: "minus.circle") })
        }
        .accessibilityIdentifier(DatabaseAccessibilityID.filterRemove)
      }
      .shadowMenuContent()
    } label: {
      DatabaseMoreLabel(title: Text("Condition Options", tableName: "Database"))
    }
    .databaseMenu()
    .accessibilityIdentifier(DatabaseAccessibilityID.filterMore(key))
  }
}

/// What a menu in a sentence shows: its choice and a mark that there are others.
struct MenuValue: View {
  let title: Text
  var isStrong = false

  var body: some View {
    HStack(spacing: Spacing.space1) {
      title.lineLimit(1).fontWeight(isStrong ? .medium : .regular)
      Image(systemName: "chevron.up.chevron.down").imageScale(.small).foregroundStyle(ShadowColor.textTertiary).accessibilityHidden(true)
    }
    .foregroundStyle(ShadowColor.textPrimary)
    .frame(minHeight: IconButton.side)
    .contentShape(Rectangle())
  }
}

/// What a condition compares with, in the control its type asks for.
struct FilterOperandView: View {
  let item: UUID
  let condition: FilterCondition
  let field: DatabaseField
  let snapshot: DatabaseSnapshot
  let editing: FilterEditing
  let today: CivilDate
  @Environment(PanelPath.self) private var path

  private var key: String { RowKey.make(item) }

  @ViewBuilder var body: some View {
    switch condition.comparison.operandKind(for: field.shape) {
    case .none: EmptyView()
    case .text:
      FilterTextField(text: condition.operand.typedText, prompt: Text("Words", tableName: "Database"), identifier: DatabaseAccessibilityID.filterText(key)) { text in
        editing.set(text.isEmpty ? .none : .text(text), of: item)
      }
    case .number:
      FilterTextField(
        text: condition.operand.number.map { CellTyping.text(of: .number($0), as: .number(field.config.numberStyle), locale: .autoupdatingCurrent) } ?? "",
        prompt: Text("Number", tableName: "Database"), isNumber: true, identifier: DatabaseAccessibilityID.filterText(key)
      ) { text in
        editing.set(CellTyping.number(text, style: field.config.numberStyle, locale: .autoupdatingCurrent).map { .number($0) } ?? .none, of: item)
      }
    case .flag:
      Picker(selection: Binding(get: { condition.operand != .flag(false) }, set: { editing.set(.flag($0), of: item) })) {
        Text("Checked", tableName: "Database").tag(true)
        Text("Unchecked", tableName: "Database").tag(false)
      } label: {
        Text("Value", tableName: "Database")
      }
      .labelsHidden()
      .pickerStyle(.segmented)
      .fixedSize()
      .accessibilityIdentifier(DatabaseAccessibilityID.filterFlag(key))
    case .options, .pages, .tags: chosen
    case .day: day
    case .span: span
    }
  }

  /// Choices from a list have a page of their own, since the list can be long.
  private var chosen: some View {
    Button {
      path.push(.operand(item))
    } label: {
      HStack(spacing: Spacing.space2) {
        if let words = FilterWords.operand(of: condition, field: field, snapshot: snapshot, today: today) {
          Text(verbatim: words).lineLimit(2).multilineTextAlignment(.leading)
        } else {
          Text("Choose…", tableName: "Database").foregroundStyle(ShadowColor.accentText)
        }
        Spacer(minLength: Spacing.space2)
        Image(systemName: "chevron.forward").imageScale(.small).foregroundStyle(ShadowColor.textTertiary).accessibilityHidden(true)
      }
      .padding(.trailing, Spacing.space2)
      .frame(minHeight: IconButton.side)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier(DatabaseAccessibilityID.filterChoose(key))
  }

  private var day: some View {
    HStack(spacing: Spacing.space2) {
      Menu {
        Group {
          ForEach(RelativeDay.allCases, id: \.self) { choice in
            ShadowMenuChoice(isSelected: condition.operand == .relativeDay(choice), identifier: DatabaseAccessibilityID.filterDay(choice.rawValue)) {
              editing.set(.relativeDay(choice), of: item)
            } title: {
              Text(FilterWords.name(of: choice))
            }
          }
          Divider()
          ShadowMenuChoice(isSelected: condition.operand.day != nil, identifier: DatabaseAccessibilityID.filterExactDay) {
            editing.set(.day(condition.operand.day ?? today), of: item)
          } title: {
            Text("Exact Date", tableName: "Database")
          }
        }
        .shadowMenuContent()
      } label: {
        MenuValue(title: relativeDay.map { Text(FilterWords.name(of: $0)) } ?? Text("Exact Date", tableName: "Database"))
      }
      .databaseMenu()
      .accessibilityIdentifier(DatabaseAccessibilityID.filterDayMenu(key))
      if let day = condition.operand.day {
        DatePicker(
          selection: Binding(get: { day.date(in: .gmt) }, set: { editing.set(.day(CivilDate($0, in: .gmt)), of: item) }), displayedComponents: .date
        ) { Text("Date", tableName: "Database") }
        .labelsHidden()
        .environment(\.timeZone, .gmt)
        .accessibilityIdentifier(DatabaseAccessibilityID.filterDate(key))
      } else if let relativeDay {
        Text(verbatim: DateText.day(relativeDay.day(from: today))).foregroundStyle(ShadowColor.textSecondary)
      }
    }
  }

  private var relativeDay: RelativeDay? { if case .relativeDay(let day) = condition.operand { day } else { nil } }

  private var span: some View {
    let chosen: RelativeSpan? = if case .span(let span) = condition.operand { span } else { nil }
    return HStack(spacing: Spacing.space2) {
      Menu {
        ForEach(RelativeSpan.allCases, id: \.self) { choice in
          ShadowMenuChoice(isSelected: choice == chosen, identifier: DatabaseAccessibilityID.filterSpan(choice.rawValue)) {
            editing.set(.span(choice), of: item)
          } title: {
            Text(FilterWords.name(of: choice))
          }
        }
        .shadowMenuContent()
      } label: {
        MenuValue(title: chosen.map { Text(FilterWords.name(of: $0)) } ?? Text("Choose…", tableName: "Database"))
      }
      .databaseMenu()
      .accessibilityIdentifier(DatabaseAccessibilityID.filterSpanMenu(key))
      if let chosen {
        let days = chosen.days(from: today, firstWeekday: editing.firstWeekday)
        Text(verbatim: "\(DateText.day(days.lowerBound)) – \(DateText.day(days.upperBound))")
          .shadowFont(.footnote)
          .foregroundStyle(ShadowColor.textSecondary)
          .lineLimit(1)
          .minimumScaleFactor(0.8)
      }
    }
  }
}

/// Keeps what is typed while the condition takes only what it understands of it.
private struct FilterTextField: View {
  let text: String
  let prompt: Text
  var isNumber = false
  let identifier: String
  let change: (String) -> Void
  @State private var typed: String
  @FocusState private var isFocused: Bool

  init(text: String, prompt: Text, isNumber: Bool = false, identifier: String, change: @escaping (String) -> Void) {
    self.text = text
    self.prompt = prompt
    self.isNumber = isNumber
    self.identifier = identifier
    self.change = change
    _typed = State(initialValue: text)
  }

  var body: some View {
    TextField(text: $typed, prompt: prompt.shadowPrompt()) { prompt }
      .focused($isFocused)
      .autocorrectionDisabled()
      #if os(iOS)
        .keyboardType(isNumber ? .numbersAndPunctuation : .default)
      #endif
      .shadowField(isFocused: isFocused, identifier: identifier)
      .padding(.trailing, Spacing.space2)
      .onChange(of: typed) { if isFocused { change(typed) } }
      .onChange(of: isFocused) { if !isFocused { typed = text } }
      .onChange(of: text) { if !isFocused { typed = text } }
  }
}

/// Chooses the options, rows or tags a condition compares with.
struct FilterOperandPage: View {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot
  let editing: FilterEditing
  let item: UUID
  @State private var search = ""

  var body: some View {
    if let condition = editing.condition(item), let field = snapshot.field(condition.field) {
      switch condition.comparison.operandKind(for: field.shape) {
      case .pages:
        if let database = field.config.relatedDatabase {
          let chosen: [PageID] = if case .pages(let ids) = condition.operand { ids } else { [] }
          RowChoiceList(
            database: database, workspace: model.services.workspace, search: $search, chosen: chosen,
            names: snapshot.lookup.labels(of: chosen),
            choose: { id, _ in set(chosen.toggling(id)) { .pages($0) } })
        } else {
          PanelNote(Text("Choose the related database in the property’s settings.", tableName: "Database")).padding(Spacing.space5)
          Spacer(minLength: 0)
        }
      case .tags:
        let chosen: [TagID] = if case .tags(let ids) = condition.operand { ids } else { [] }
        TagChoiceList(workspace: model.services.workspace, search: $search, chosen: chosen, choose: { id in set(chosen.toggling(id)) { .tags($0) } })
      default:
        let chosen: [OptionID] = if case .options(let ids) = condition.operand { ids } else { [] }
        let options = snapshot.options(of: field)
        ChoiceList(
          prompt: Text("Find an option", tableName: "Database"), search: $search,
          items: options.filter { NewChoice.matches($0.name, search) }.map { .init(id: $0.id, name: $0.name, key: RowKey.make($0.id.uuid)) }, chosen: Set(chosen),
          choose: { id in set(chosen.toggling(id)) { .options($0) } }, make: { _ in },
          label: { id in
            if let option = options.first(where: { $0.id == id }) { ColorChip(title: option.name, color: option.color, showsDot: field.form.type == .status) }
          })
      }
    } else {
      Spacer(minLength: 0)
    }
  }

  private func set<ID>(_ ids: [ID], _ operand: ([ID]) -> FilterOperand) { editing.set(ids.isEmpty ? .none : operand(ids), of: item) }
}

nonisolated extension Array where Element: Equatable {
  func toggling(_ element: Element) -> [Element] { contains(element) ? filter { $0 != element } : self + [element] }
}

extension FilterDraft {
  static func newCondition(for field: DatabaseField) -> FilterCondition {
    ConditionChange.new(for: field.key, shape: field.shape, offered: FilterOperator.offered(for: field))
  }
}

extension DatabaseSnapshot {
  /// What rows can be filtered by, sorted by and calculated from: everything this version understands.
  var filterFields: [DatabaseField] { fields.filter { if case .unsupported = $0.form { false } else { true } } }

  func options(of field: DatabaseField) -> [OptionRecord] { if case .property(let property) = field.key { lookup.options(of: property) } else { [] } }
}

extension FilterOperand {
  fileprivate var typedText: String { if case .text(let text) = self { text } else { "" } }
  fileprivate var number: Decimal? { if case .number(let number) = self { number } else { nil } }
  fileprivate var day: CivilDate? { if case .day(let day) = self { day } else { nil } }
}
