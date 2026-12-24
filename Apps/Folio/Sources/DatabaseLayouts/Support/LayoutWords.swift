import FolioCore
import Foundation

/// The names that a database leaves to the app: of fields every row has, of groups without a value, and of what a column can work out.
nonisolated enum LayoutWords {
  static func name(of field: DatabaseField) -> String {
    guard field.name.isEmpty else { return field.name }
    return switch field.key {
    case .title: String(localized: "Title", table: "DatabaseLayouts")
    case .tags: String(localized: "Tags", table: "DatabaseLayouts")
    case .created: String(localized: "Created", table: "DatabaseLayouts")
    case .edited: String(localized: "Edited", table: "DatabaseLayouts")
    case .property, .unknown: String(localized: "Untitled", table: "DatabaseLayouts")
    }
  }

  static func title(of group: RowGroup.Key, in snapshot: DatabaseSnapshot, _ text: ValueText) -> String {
    switch group {
    case .status(.todo): String(localized: "To do", table: "DatabaseLayouts")
    case .status(.active): String(localized: "In progress", table: "DatabaseLayouts")
    case .status(.done): String(localized: "Done", table: "DatabaseLayouts")
    case .none:
      if let field = snapshot.grouping.flatMap({ snapshot.field($0.field) }) {
        String(localized: "No \(name(of: field))", table: "DatabaseLayouts")
      } else {
        String(localized: "All Rows", table: "DatabaseLayouts")
      }
    case .date(let day, let granularity): date(day, granularity)
    default: snapshot.title(of: group, in: text) ?? String(localized: "Untitled", table: "DatabaseLayouts")
    }
  }

  static func title(of row: DatabaseRow) -> String { row.title.isEmpty ? String(localized: "Untitled", table: "DatabaseLayouts") : row.title }

  static func calculation(_ function: RollupFunction) -> LocalizedStringResource {
    switch function {
    case .showAll: LocalizedStringResource("Show All", table: "DatabaseLayouts")
    case .showUnique: LocalizedStringResource("Show Unique", table: "DatabaseLayouts")
    case .countAll: LocalizedStringResource("Count All", table: "DatabaseLayouts")
    case .countValues: LocalizedStringResource("Count Values", table: "DatabaseLayouts")
    case .countUnique: LocalizedStringResource("Count Unique", table: "DatabaseLayouts")
    case .countEmpty: LocalizedStringResource("Count Empty", table: "DatabaseLayouts")
    case .percentEmpty: LocalizedStringResource("Percent Empty", table: "DatabaseLayouts")
    case .percentFilled: LocalizedStringResource("Percent Filled", table: "DatabaseLayouts")
    case .percentChecked: LocalizedStringResource("Percent Checked", table: "DatabaseLayouts")
    case .sum: LocalizedStringResource("Sum", table: "DatabaseLayouts")
    case .average: LocalizedStringResource("Average", table: "DatabaseLayouts")
    case .median: LocalizedStringResource("Median", table: "DatabaseLayouts")
    case .minimum: LocalizedStringResource("Minimum", table: "DatabaseLayouts")
    case .maximum: LocalizedStringResource("Maximum", table: "DatabaseLayouts")
    case .range: LocalizedStringResource("Range", table: "DatabaseLayouts")
    case .earliest: LocalizedStringResource("Earliest", table: "DatabaseLayouts")
    case .latest: LocalizedStringResource("Latest", table: "DatabaseLayouts")
    }
  }

  static func symbol(of field: DatabaseField) -> String {
    switch field.form {
    case .title: "textformat"
    case .tags: "tag"
    case .unsupported: "questionmark.square.dashed"
    case .type(let type):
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
  }

  static func date(_ day: CivilDate, _ granularity: DateGranularity, locale: Locale = .autoupdatingCurrent) -> String {
    let style = Date.FormatStyle(locale: locale, timeZone: .gmt)
    let date = day.date(in: .gmt)
    return switch granularity {
    case .day: date.formatted(style.weekday(.abbreviated).day().month(.abbreviated).year())
    case .week: String(localized: "Week of \(date.formatted(style.day().month(.abbreviated).year()))", table: "DatabaseLayouts")
    case .month: date.formatted(style.month(.wide).year())
    case .year: date.formatted(style.year())
    }
  }

  /// A day with its weekday, as VoiceOver reads it.
  static func fullDay(_ day: CivilDate, locale: Locale = .autoupdatingCurrent) -> String {
    day.date(in: .gmt).formatted(Date.FormatStyle(locale: locale, timeZone: .gmt).weekday(.wide).day().month(.wide).year())
  }
}

/// A row in words, for VoiceOver: each property that says something, by its name.
nonisolated enum RowSpeech {
  static func text(_ row: DatabaseRow, _ fields: [DatabaseField], _ text: ValueText) -> String {
    fields.compactMap { field in
      guard field.key != .title else { return nil }
      let value = value(row[field.key], field, text)
      return value.isEmpty ? nil : String(localized: "\(LayoutWords.name(of: field)): \(value)", table: "DatabaseLayouts")
    }.joined(separator: ", ")
  }

  static func value(_ value: ComputedValue, _ field: DatabaseField, _ text: ValueText) -> String {
    if case .error = value { return String(localized: "This value can’t be worked out", table: "DatabaseLayouts") }
    return text.string(for: value, in: field)
  }

  /// `Sum: 1,200`, with the name of the column it belongs to.
  static func calculation(_ value: ComputedValue, _ function: RollupFunction, _ field: DatabaseField, _ text: ValueText) -> String {
    let name = String(localized: LayoutWords.calculation(function))
    let result = text.string(for: value, of: function, in: field)
    let shown = result.isEmpty ? "–" : result
    return String(localized: "\(name): \(shown)", table: "DatabaseLayouts")
  }
}
