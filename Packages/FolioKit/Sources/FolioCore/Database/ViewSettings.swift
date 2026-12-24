import Foundation
import ShadowCore

/// The names are frozen: a synced view carries them.
public enum ViewLayout: String, CaseIterable, Hashable, Sendable {
  case table
  case board
  case list
  case gallery
  case calendar
  case timeline
}

public enum FilterOperator: String, CaseIterable, Hashable, Sendable {
  case equals
  case notEquals = "not_equals"
  case contains
  case notContains = "not_contains"
  case startsWith = "starts_with"
  case endsWith = "ends_with"
  case isEmpty = "is_empty"
  case isNotEmpty = "is_not_empty"
  case greater
  case greaterOrEqual = "greater_or_equal"
  case less
  case lessOrEqual = "less_or_equal"
  case before
  case onOrBefore = "on_or_before"
  case after
  case onOrAfter = "on_or_after"
  /// Within a stretch of days counted from today.
  case within
}

/// A day that follows today, so that "due before today" stays true tomorrow.
public enum RelativeDay: String, CaseIterable, Hashable, Sendable {
  case today
  case tomorrow
  case yesterday
  case weekAgo = "week_ago"
  case weekAhead = "week_ahead"
  case monthAgo = "month_ago"
  case monthAhead = "month_ahead"
}

public enum RelativeSpan: String, CaseIterable, Hashable, Sendable {
  case thisWeek = "this_week"
  case pastWeek = "past_week"
  case nextWeek = "next_week"
  case thisMonth = "this_month"
  case pastMonth = "past_month"
  case nextMonth = "next_month"
  case thisYear = "this_year"
  case pastYear = "past_year"
  case nextYear = "next_year"
}

public enum FilterOperand: Hashable, Sendable, StoredValue {
  case none
  case text(String)
  case number(Decimal)
  case flag(Bool)
  /// Any of the options.
  case options([OptionID])
  case pages([PageID])
  case tags([TagID])
  case day(CivilDate)
  case relativeDay(RelativeDay)
  case span(RelativeSpan)

  public init?(stored: JSONValue) {
    guard !stored.isNull else {
      self = .none
      return
    }
    guard let members = stored.objectValue, members.count == 1, let (name, value) = members.first else { return nil }
    let read: FilterOperand? =
      switch name {
      case "text": value.stringValue.map { .text($0) }
      case "number": value.stringValue.flatMap(DecimalText.number).map { .number($0) }
      case "flag": value.boolValue.map { .flag($0) }
      case "options": [OptionID](stored: value).map { .options($0) }
      case "pages": [PageID](stored: value).map { .pages($0) }
      case "tags": [TagID](stored: value).map { .tags($0) }
      case "day": CivilDate(stored: value).map { .day($0) }
      case "relative": value.stringValue.flatMap(RelativeDay.init(rawValue:)).map { .relativeDay($0) }
      case "span": value.stringValue.flatMap(RelativeSpan.init(rawValue:)).map { .span($0) }
      default: nil
      }
    guard let read else { return nil }
    self = read
  }

  public var stored: JSONValue {
    switch self {
    case .none: .null
    case .text(let text): .object(["text": .string(text)])
    case .number(let number): .object(["number": .string(DecimalText.string(number))])
    case .flag(let flag): .object(["flag": .bool(flag)])
    case .options(let ids): .object(["options": ids.stored])
    case .pages(let ids): .object(["pages": ids.stored])
    case .tags(let ids): .object(["tags": ids.stored])
    case .day(let day): .object(["day": day.stored])
    case .relativeDay(let day): .object(["relative": .string(day.rawValue)])
    case .span(let span): .object(["span": .string(span.rawValue)])
    }
  }
}

public struct FilterCondition: Hashable, Sendable {
  public var field: FieldKey
  public var comparison: FilterOperator
  public var operand: FilterOperand

  public init(_ field: FieldKey, _ comparison: FilterOperator, _ operand: FilterOperand = .none) {
    self.field = field
    self.comparison = comparison
    self.operand = operand
  }
}

public indirect enum FilterNode: Hashable, Sendable, StoredValue {
  case condition(FilterCondition)
  case all([FilterNode])
  case any([FilterNode])

  public static let maximumDepth = 8

  public init?(stored: JSONValue) {
    self.init(stored: stored, depth: 0)
  }

  private init?(stored: JSONValue, depth: Int) {
    guard depth < Self.maximumDepth, let members = stored.objectValue else { return nil }
    if let nodes = members["all"]?.arrayValue ?? members["any"]?.arrayValue {
      let read = nodes.compactMap { FilterNode(stored: $0, depth: depth + 1) }
      guard read.count == nodes.count else { return nil }
      self = members["all"] == nil ? .any(read) : .all(read)
    } else {
      guard let field = members["field"].flatMap(FieldKey.init(stored:)), let comparison = members["is"]?.stringValue.flatMap(FilterOperator.init(rawValue:)),
        let operand = FilterOperand(stored: members["value"] ?? .null)
      else { return nil }
      self = .condition(FilterCondition(field, comparison, operand))
    }
  }

  public var stored: JSONValue {
    switch self {
    case .condition(let condition):
      .object(
        ["field": condition.field.stored, "is": .string(condition.comparison.rawValue)].merging(condition.operand == .none ? [:] : ["value": condition.operand.stored]) { $1 })
    case .all(let nodes): .object(["all": nodes.stored])
    case .any(let nodes): .object(["any": nodes.stored])
    }
  }

  public var conditions: [FilterCondition] {
    switch self {
    case .condition(let condition): [condition]
    case .all(let nodes), .any(let nodes): nodes.flatMap(\.conditions)
    }
  }
}

public struct SortRule: Hashable, Sendable, StoredValue {
  public var field: FieldKey
  public var isAscending: Bool

  public init(_ field: FieldKey, ascending: Bool = true) {
    self.field = field
    isAscending = ascending
  }

  public init?(stored: JSONValue) {
    guard let field = stored["field"].flatMap(FieldKey.init(stored:)) else { return nil }
    self.init(field, ascending: stored["descending"]?.boolValue != true)
  }

  public var stored: JSONValue { .object(["field": field.stored].merging(isAscending ? [:] : ["descending": .bool(true)]) { $1 }) }
}

public enum DateGranularity: String, CaseIterable, Hashable, Sendable {
  case day
  case week
  case month
  case year
}

public struct GroupingRule: Hashable, Sendable, StoredValue {
  public var field: FieldKey
  public var granularity: DateGranularity
  public var hidesEmpty: Bool
  /// The groups folded or taken off the board, by `RowGroup.Key.text`.
  public var hidden: [String]

  public init(_ field: FieldKey, granularity: DateGranularity = .month, hidesEmpty: Bool = false, hidden: [String] = []) {
    self.field = field
    self.granularity = granularity
    self.hidesEmpty = hidesEmpty
    self.hidden = hidden
  }

  public init?(stored: JSONValue) {
    guard let field = stored["field"].flatMap(FieldKey.init(stored:)) else { return nil }
    self.init(
      field, granularity: stored["by"]?.stringValue.flatMap(DateGranularity.init(rawValue:)) ?? .month, hidesEmpty: stored["hides_empty"]?.boolValue ?? false,
      hidden: stored["hidden"].flatMap([String].init(stored:)) ?? [])
  }

  public var stored: JSONValue {
    var members: [String: JSONValue] = ["field": field.stored, "by": .string(granularity.rawValue)]
    if hidesEmpty { members["hides_empty"] = .bool(true) }
    if !hidden.isEmpty { members["hidden"] = hidden.stored }
    return .object(members)
  }
}

/// A property as one view shows it. A property a view does not list is shown last in a table and hidden elsewhere.
public struct ViewColumn: Hashable, Sendable, StoredValue {
  public var field: FieldKey
  public var isVisible: Bool
  public var width: Int?

  public init(_ field: FieldKey, visible: Bool = true, width: Int? = nil) {
    self.field = field
    isVisible = visible
    self.width = width
  }

  public init?(stored: JSONValue) {
    guard let field = stored["field"].flatMap(FieldKey.init(stored:)) else { return nil }
    self.init(field, visible: stored["hidden"]?.boolValue != true, width: stored["width"].flatMap(Int.init(stored:)))
  }

  public var stored: JSONValue {
    var members: [String: JSONValue] = ["field": field.stored]
    if !isVisible { members["hidden"] = .bool(true) }
    members["width"] = width?.stored
    return .object(members)
  }
}

public enum CardSize: String, CaseIterable, Hashable, Sendable {
  case small
  case medium
  case large
}

public enum CardPreview: Hashable, Sendable, StoredValue {
  case none
  case cover
  case content
  case files(PropertyID)

  public init?(stored: JSONValue) {
    guard let text = stored.stringValue else { return nil }
    switch text {
    case "none": self = .none
    case "cover": self = .cover
    case "content": self = .content
    default:
      guard let id = PropertyID(text) else { return nil }
      self = .files(id)
    }
  }

  public var stored: JSONValue {
    switch self {
    case .none: "none"
    case .cover: "cover"
    case .content: "content"
    case .files(let id): id.stored
    }
  }
}

public enum TimelineScale: String, CaseIterable, Hashable, Sendable {
  case week
  case month
  case quarter
  case year
}

public struct ViewOptions: StoredObject {
  public var members: [String: JSONValue] = [:]

  public init() {}

  public var cardSize: CardSize {
    get { choice("card_size", .medium) }
    set { setChoice("card_size", newValue, default: .medium) }
  }

  public var preview: CardPreview {
    get { value("preview") ?? .cover }
    set { set("preview", newValue) }
  }

  /// The date a calendar places a row by, and where a timeline's bar starts.
  public var dateField: FieldKey? {
    get { value("date") }
    set { set("date", newValue) }
  }

  /// Where a timeline's bar ends; nil takes the end of `dateField`'s own range.
  public var endField: FieldKey? {
    get { value("end") }
    set { set("end", newValue) }
  }

  public var timelineScale: TimelineScale {
    get { choice("scale", .month) }
    set { setChoice("scale", newValue, default: .month) }
  }

  public var wrapsCells: Bool {
    get { flag("wrap") }
    set { setFlag("wrap", newValue) }
  }

  /// What the foot of each table column works out.
  public var calculations: [FieldKey: RollupFunction] {
    get {
      let entries = (members["calculations"]?.objectValue ?? [:]).compactMap { name, value in
        FieldKey(name).flatMap { key in value.stringValue.flatMap(RollupFunction.init(rawValue:)).map { (key, $0) } }
      }
      return Dictionary(entries) { first, _ in first }
    }
    set { members["calculations"] = newValue.isEmpty ? nil : .object(Dictionary(uniqueKeysWithValues: newValue.map { ($0.key.text, JSONValue.string($0.value.rawValue)) })) }
  }
}
