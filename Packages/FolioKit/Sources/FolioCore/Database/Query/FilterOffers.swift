import ShadowCore

/// What a condition compares with, which decides the control that asks for it.
public enum FilterOperandKind: Hashable, Sendable {
  case none
  case text
  case number
  case flag
  case options
  case pages
  case tags
  /// A day, or one counted from today.
  case day
  case span
}

extension FilterOperator {
  /// The operators worth offering for values of a shape, in the order a menu lists them.
  public static func offered(for shape: ValueShape) -> [FilterOperator] {
    switch shape {
    case .text: [.contains, .notContains, .equals, .notEquals, .startsWith, .endsWith, .isEmpty, .isNotEmpty]
    case .number: [.equals, .notEquals, .greater, .greaterOrEqual, .less, .lessOrEqual, .isEmpty, .isNotEmpty]
    case .flag: [.equals, .notEquals]
    case .date: [.equals, .before, .onOrBefore, .after, .onOrAfter, .within, .isEmpty, .isNotEmpty]
    case .options, .pages, .tags, .list: [.contains, .notContains, .isEmpty, .isNotEmpty]
    case .files: [.isNotEmpty, .isEmpty, .contains, .notContains]
    case .unknown: [.contains, .notContains, .equals, .notEquals, .isEmpty, .isNotEmpty]
    }
  }

  /// A property that holds one option is asked whether it is one of some; one that holds many, whether it has one of some.
  public static func offered(for type: PropertyType) -> [FilterOperator] {
    type == .select || type == .status ? [.equals, .notEquals, .isEmpty, .isNotEmpty] : offered(for: type.shape)
  }

  public static func offered(for field: DatabaseField) -> [FilterOperator] {
    guard let type = field.form.type, type != .rollup, type != .formula else { return offered(for: field.shape) }
    return offered(for: type)
  }

  public func operandKind(for shape: ValueShape) -> FilterOperandKind {
    switch self {
    case .isEmpty, .isNotEmpty: return .none
    case .within: return .span
    default: break
    }
    return switch shape {
    case .text, .files, .list, .unknown: .text
    case .number: .number
    case .flag: .flag
    case .date: .day
    case .options: .options
    case .pages: .pages
    case .tags: .tags
    }
  }
}

extension RelativeDay {
  public func day(from today: CivilDate) -> CivilDate {
    switch self {
    case .today: today
    case .tomorrow: today.adding(days: 1)
    case .yesterday: today.adding(days: -1)
    case .weekAgo: today.adding(days: -7)
    case .weekAhead: today.adding(days: 7)
    case .monthAgo: today.adding(months: -1)
    case .monthAhead: today.adding(months: 1)
    }
  }
}

extension RelativeSpan {
  /// The first and last day. "This" is the calendar's week, month or year around today; "past" ends with today and "next" starts with it, each as long as a week, a
  /// month or a year.
  public func days(from today: CivilDate, firstWeekday: Int) -> ClosedRange<CivilDate> {
    switch self {
    case .thisWeek:
      let start = today.startOfWeek(firstWeekday: firstWeekday)
      return Self.range(start, start.adding(days: 6))
    case .thisMonth: return Self.range(today.startOfMonth, today.startOfMonth.adding(months: 1).adding(days: -1))
    case .thisYear: return Self.range(today.startOfYear, today.startOfYear.adding(months: 12).adding(days: -1))
    case .pastWeek: return Self.range(today.adding(days: -6), today)
    case .pastMonth: return Self.range(today.adding(months: -1).adding(days: 1), today)
    case .pastYear: return Self.range(today.adding(months: -12).adding(days: 1), today)
    case .nextWeek: return Self.range(today, today.adding(days: 6))
    case .nextMonth: return Self.range(today, today.adding(months: 1).adding(days: -1))
    case .nextYear: return Self.range(today, today.adding(months: 12).adding(days: -1))
    }
  }

  /// Days stop at the ends of the calendar, where a span can shrink to nothing.
  private static func range(_ first: CivilDate, _ last: CivilDate) -> ClosedRange<CivilDate> { first...max(first, last) }
}
