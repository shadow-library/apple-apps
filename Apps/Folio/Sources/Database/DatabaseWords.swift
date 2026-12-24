import FolioCore
import Foundation

/// Names and symbols for what the core leaves to the app: types, layouts, operators, calculations and the fields every row has.
nonisolated enum DatabaseWords {
  static func name(of field: DatabaseField) -> String { field.name.isEmpty ? name(of: field.key) : field.name }

  static func name(of key: FieldKey) -> String {
    switch key {
    case .title: String(localized: "Title", table: "Database")
    case .tags: String(localized: "Tags", table: "Database")
    case .created: String(localized: "Created", table: "Database")
    case .edited: String(localized: "Edited", table: "Database")
    case .property, .unknown: String(localized: "Untitled", table: "Database")
    }
  }

  /// The field a setting names, which may be gone or one only a newer version has.
  static func name(of key: FieldKey, in snapshot: DatabaseSnapshot) -> String {
    if key.isUnknown { return String(localized: NewerVersion.name) }
    return snapshot.field(key).map(name) ?? String(localized: "Deleted property", table: "Database")
  }

  static func name(of view: ViewRecord) -> String { view.name.isEmpty ? String(localized: name(of: view.layout)) : view.name }
  static func name(of layout: StoredChoice<ViewLayout>) -> LocalizedStringResource { layout.known.map(name) ?? NewerVersion.name }
  static func symbol(of layout: StoredChoice<ViewLayout>) -> String { layout.known.map(symbol) ?? NewerVersion.symbol }

  static func title(of page: PageLabel?) -> String {
    guard let title = page?.title, !title.isEmpty else { return String(localized: "Untitled", table: "Database") }
    return title
  }

  static func name(of layout: ViewLayout) -> LocalizedStringResource {
    switch layout {
    case .table: LocalizedStringResource("Table", table: "Database")
    case .board: LocalizedStringResource("Board", table: "Database")
    case .list: LocalizedStringResource("List", table: "Database")
    case .gallery: LocalizedStringResource("Gallery", table: "Database")
    case .calendar: LocalizedStringResource("Calendar", table: "Database")
    case .timeline: LocalizedStringResource("Timeline", table: "Database")
    }
  }

  static func symbol(of layout: ViewLayout) -> String {
    switch layout {
    case .table: "tablecells"
    case .board: "rectangle.split.3x1"
    case .list: "list.bullet"
    case .gallery: "square.grid.2x2"
    case .calendar: "calendar"
    case .timeline: "chart.bar.xaxis"
    }
  }

  static func name(of type: PropertyType) -> LocalizedStringResource {
    switch type {
    case .text: LocalizedStringResource("Text", table: "Database")
    case .number: LocalizedStringResource("Number", table: "Database")
    case .select: LocalizedStringResource("Select", table: "Database")
    case .multiSelect: LocalizedStringResource("Multi-Select", table: "Database")
    case .status: LocalizedStringResource("Status", table: "Database")
    case .date: LocalizedStringResource("Date", table: "Database")
    case .checkbox: LocalizedStringResource("Checkbox", table: "Database")
    case .url: LocalizedStringResource("Web Address", table: "Database")
    case .email: LocalizedStringResource("Email", table: "Database")
    case .phone: LocalizedStringResource("Phone", table: "Database")
    case .files: LocalizedStringResource("Files", table: "Database")
    case .relation: LocalizedStringResource("Relation", table: "Database")
    case .rollup: LocalizedStringResource("Rollup", table: "Database")
    case .formula: LocalizedStringResource("Formula", table: "Database")
    case .createdTime: LocalizedStringResource("Created Time", table: "Database")
    case .editedTime: LocalizedStringResource("Edited Time", table: "Database")
    }
  }

  /// One line for the list of types.
  static func summary(of type: PropertyType) -> LocalizedStringResource {
    switch type {
    case .text: LocalizedStringResource("Words of any length", table: "Database")
    case .number: LocalizedStringResource("Amounts, percentages and money", table: "Database")
    case .select: LocalizedStringResource("One of your options", table: "Database")
    case .multiSelect: LocalizedStringResource("Any number of your options", table: "Database")
    case .status: LocalizedStringResource("Where the work stands", table: "Database")
    case .date: LocalizedStringResource("A day, a time or a range", table: "Database")
    case .checkbox: LocalizedStringResource("A box to check", table: "Database")
    case .url: LocalizedStringResource("A link to a website", table: "Database")
    case .email: LocalizedStringResource("An email address", table: "Database")
    case .phone: LocalizedStringResource("A phone number", table: "Database")
    case .files: LocalizedStringResource("Pictures and documents", table: "Database")
    case .relation: LocalizedStringResource("Rows of a database", table: "Database")
    case .rollup: LocalizedStringResource("A summary of related rows", table: "Database")
    case .formula: LocalizedStringResource("A value worked out from others", table: "Database")
    case .createdTime: LocalizedStringResource("When the row was made", table: "Database")
    case .editedTime: LocalizedStringResource("When the row last changed", table: "Database")
    }
  }

  static func symbol(of type: PropertyType) -> String {
    switch type {
    case .text: "text.alignleft"
    case .number: "number"
    case .select: "chevron.down.circle"
    case .multiSelect: "list.bullet"
    case .status: "circle.dashed"
    case .date: "calendar"
    case .checkbox: "checkmark.square"
    case .url: "link"
    case .email: "envelope"
    case .phone: "phone"
    case .files: "paperclip"
    case .relation: "arrow.up.right"
    case .rollup: "arrow.triangle.merge"
    case .formula: "function"
    case .createdTime, .editedTime: "clock"
    }
  }

  static func symbol(of form: DatabaseField.Form) -> String {
    switch form {
    case .title: "textformat"
    case .tags: "tag"
    case .unsupported: NewerVersion.symbol
    case .type(let type): symbol(of: type)
    }
  }

  static func name(of group: StatusGroup) -> LocalizedStringResource {
    switch group {
    case .todo: LocalizedStringResource("To do", table: "Database")
    case .active: LocalizedStringResource("In progress", table: "Database")
    case .done: LocalizedStringResource("Done", table: "Database")
    }
  }

  static func name(of granularity: DateGranularity) -> LocalizedStringResource {
    switch granularity {
    case .day: LocalizedStringResource("Day", table: "Database")
    case .week: LocalizedStringResource("Week", table: "Database")
    case .month: LocalizedStringResource("Month", table: "Database")
    case .year: LocalizedStringResource("Year", table: "Database")
    }
  }

  static func name(of scale: TimelineScale) -> LocalizedStringResource {
    switch scale {
    case .week: LocalizedStringResource("Week", table: "Database")
    case .month: LocalizedStringResource("Month", table: "Database")
    case .quarter: LocalizedStringResource("Quarter", table: "Database")
    case .year: LocalizedStringResource("Year", table: "Database")
    }
  }

  static func name(of size: CardSize) -> LocalizedStringResource {
    switch size {
    case .small: LocalizedStringResource("Small", table: "Database")
    case .medium: LocalizedStringResource("Medium", table: "Database")
    case .large: LocalizedStringResource("Large", table: "Database")
    }
  }

  static func name(of style: NumberStyle) -> LocalizedStringResource {
    switch style {
    case .plain: LocalizedStringResource("Plain", table: "Database")
    case .grouped: LocalizedStringResource("With Separators", table: "Database")
    case .percent: LocalizedStringResource("Percent", table: "Database")
    case .currency: LocalizedStringResource("Currency", table: "Database")
    }
  }

  static func name(of function: RollupFunction) -> LocalizedStringResource {
    switch function {
    case .showAll: LocalizedStringResource("Show All", table: "Database")
    case .showUnique: LocalizedStringResource("Show Unique", table: "Database")
    case .countAll: LocalizedStringResource("Count All", table: "Database")
    case .countValues: LocalizedStringResource("Count Values", table: "Database")
    case .countUnique: LocalizedStringResource("Count Unique", table: "Database")
    case .countEmpty: LocalizedStringResource("Count Empty", table: "Database")
    case .percentEmpty: LocalizedStringResource("Percent Empty", table: "Database")
    case .percentFilled: LocalizedStringResource("Percent Filled", table: "Database")
    case .percentChecked: LocalizedStringResource("Percent Checked", table: "Database")
    case .sum: LocalizedStringResource("Sum", table: "Database")
    case .average: LocalizedStringResource("Average", table: "Database")
    case .median: LocalizedStringResource("Median", table: "Database")
    case .minimum: LocalizedStringResource("Minimum", table: "Database")
    case .maximum: LocalizedStringResource("Maximum", table: "Database")
    case .range: LocalizedStringResource("Range", table: "Database")
    case .earliest: LocalizedStringResource("Earliest", table: "Database")
    case .latest: LocalizedStringResource("Latest", table: "Database")
    }
  }
}

/// How a condition reads, in the filter editor and in the chips above the rows.
nonisolated enum FilterWords {
  static func name(of comparison: FilterOperator, for shape: ValueShape) -> LocalizedStringResource {
    switch comparison {
    case .equals: LocalizedStringResource("is", table: "Database")
    case .notEquals: LocalizedStringResource("is not", table: "Database")
    case .contains: LocalizedStringResource("contains", table: "Database")
    case .notContains: LocalizedStringResource("does not contain", table: "Database")
    case .startsWith: LocalizedStringResource("starts with", table: "Database")
    case .endsWith: LocalizedStringResource("ends with", table: "Database")
    case .isEmpty: LocalizedStringResource("is empty", table: "Database")
    case .isNotEmpty: LocalizedStringResource("is not empty", table: "Database")
    case .greater: LocalizedStringResource("is more than", table: "Database")
    case .greaterOrEqual: LocalizedStringResource("is at least", table: "Database")
    case .less: LocalizedStringResource("is less than", table: "Database")
    case .lessOrEqual: LocalizedStringResource("is at most", table: "Database")
    case .before: LocalizedStringResource("is before", table: "Database")
    case .onOrBefore: LocalizedStringResource("is on or before", table: "Database")
    case .after: LocalizedStringResource("is after", table: "Database")
    case .onOrAfter: LocalizedStringResource("is on or after", table: "Database")
    case .within: LocalizedStringResource("is within", table: "Database")
    }
  }

  static func name(of day: RelativeDay) -> LocalizedStringResource {
    switch day {
    case .today: LocalizedStringResource("Today", table: "Database")
    case .tomorrow: LocalizedStringResource("Tomorrow", table: "Database")
    case .yesterday: LocalizedStringResource("Yesterday", table: "Database")
    case .weekAgo: LocalizedStringResource("One week ago", table: "Database")
    case .weekAhead: LocalizedStringResource("One week from now", table: "Database")
    case .monthAgo: LocalizedStringResource("One month ago", table: "Database")
    case .monthAhead: LocalizedStringResource("One month from now", table: "Database")
    }
  }

  static func name(of span: RelativeSpan) -> LocalizedStringResource {
    switch span {
    case .thisWeek: LocalizedStringResource("This week", table: "Database")
    case .pastWeek: LocalizedStringResource("Past week", table: "Database")
    case .nextWeek: LocalizedStringResource("Next week", table: "Database")
    case .thisMonth: LocalizedStringResource("This month", table: "Database")
    case .pastMonth: LocalizedStringResource("Past month", table: "Database")
    case .nextMonth: LocalizedStringResource("Next month", table: "Database")
    case .thisYear: LocalizedStringResource("This year", table: "Database")
    case .pastYear: LocalizedStringResource("Past 12 months", table: "Database")
    case .nextYear: LocalizedStringResource("Next 12 months", table: "Database")
    }
  }

  /// What a condition compares with, or nil while nothing was given.
  static func operand(of condition: FilterCondition, field: DatabaseField?, snapshot: DatabaseSnapshot, today: CivilDate) -> String? {
    let text = ValueText(shown: snapshot.lookup)
    switch condition.operand {
    case .none: return nil
    case .text(let words): return words.isEmpty ? nil : "“\(words)”"
    case .number(let number): return text.string(for: number, as: field?.numberFormat ?? .plain)
    case .flag(let flag): return flag ? String(localized: "Checked", table: "Database") : String(localized: "Unchecked", table: "Database")
    case .options(let ids): return list(ids.compactMap { snapshot.lookup.option($0)?.name })
    case .pages(let ids): return list(ids.compactMap(snapshot.lookup.page).map(DatabaseWords.title))
    case .tags(let ids): return list(ids.compactMap { snapshot.lookup.tag($0)?.name })
    case .day(let day): return DateText.day(day, today: today)
    case .relativeDay(let day): return String(localized: name(of: day))
    case .span(let span): return String(localized: name(of: span))
    }
  }

  private static func list(_ names: [String]) -> String? { names.isEmpty ? nil : names.formatted(.list(type: .or)) }

  /// One condition as a short sentence, such as “Status is Done”.
  static func sentence(_ condition: FilterCondition, in snapshot: DatabaseSnapshot, today: CivilDate) -> String {
    let field = snapshot.field(condition.field)
    let name = DatabaseWords.name(of: condition.field, in: snapshot)
    let comparison = String(localized: Self.name(of: condition.comparison, for: field?.shape ?? .unknown))
    guard condition.comparison.operandKind(for: field?.shape ?? .unknown) != .none else { return "\(name) \(comparison)" }
    return "\(name) \(comparison) \(operand(of: condition, field: field, snapshot: snapshot, today: today) ?? "…")"
  }
}

/// Why a value cannot be shown, in words. The codes are the core's.
nonisolated enum ValueErrorWords {
  static func message(for code: String) -> LocalizedStringResource {
    switch code {
    case "folio.value.broken_rollup": LocalizedStringResource("The relation or property this looks up is gone", table: "Database")
    case "folio.value.unsupported": NewerVersion.name
    default: FormulaFault(rawValue: code).map { FormulaWords.short($0) } ?? LocalizedStringResource("This value can’t be worked out", table: "Database")
    }
  }
}

nonisolated extension DatabaseWords {
  /// A group's heading, also for the ones without a value of their own.
  static func title(of group: RowGroup.Key, in snapshot: DatabaseSnapshot) -> String {
    switch group {
    case .status(let part): String(localized: name(of: part))
    case .none:
      if let field = snapshot.grouping.flatMap({ snapshot.field($0.field) }) {
        String(localized: "No \(name(of: field))", table: "Database")
      } else {
        String(localized: "All Rows", table: "Database")
      }
    default: snapshot.title(of: group, in: ValueText(shown: snapshot.lookup)) ?? String(localized: "Untitled", table: "Database")
    }
  }
}
