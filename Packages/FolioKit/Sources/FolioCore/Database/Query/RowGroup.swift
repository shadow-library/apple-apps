import Foundation
import ShadowCore

/// Rows that share a value. A row with several options, pages or tags is in the group of each.
public struct RowGroup: Sendable, Equatable, Identifiable {
  public enum Key: Hashable, Sendable {
    /// Rows without a value.
    case none
    case option(OptionID)
    case status(StatusGroup)
    case flag(Bool)
    /// The first day of a day, week, month or year.
    case date(CivilDate, DateGranularity)
    case page(PageID)
    case tag(TagID)
    case number(Decimal)
    case text(String)

    /// What `GroupingRule.hidden` stores; it never changes. A week is named by its Monday, so that it keeps its name when the owner's week starts on another day.
    public var text: String {
      switch self {
      case .none: "none"
      case .option(let id): id.text
      case .status(let group): "status:" + group.rawValue
      case .flag(let flag): flag ? "flag:true" : "flag:false"
      case .date(let day, let granularity): granularity.rawValue + ":" + (granularity == .week ? day.adding(days: (8 - day.isoWeekday) % 7) : day).description
      case .page(let id): id.text
      case .tag(let id): id.text
      case .number(let number): "number:" + DecimalText.string(number)
      case .text(let text): "text:" + text
      }
    }

    var value: ComputedValue {
      switch self {
      case .none: .empty
      case .option(let id): .options([id])
      case .status(let group): .number(Decimal(StatusGroup.allCases.firstIndex(of: group) ?? 0))
      case .flag(let flag): .flag(flag)
      case .date(let day, _): .date(DateValue(day))
      case .page(let id): .pages([id])
      case .tag(let id): .tags([id])
      case .number(let number): .number(number)
      case .text(let text): .text(text)
      }
    }
  }

  public let key: Key
  /// In the view's order.
  public let rows: [DatabaseRow]
  public let calculations: [FieldKey: ComputedValue]
  /// Folded in a table or list, taken off a board.
  public let isHidden: Bool

  public var id: Key { key }
}

extension DateGranularity {
  func start(of day: CivilDate, firstWeekday: Int) -> CivilDate {
    switch self {
    case .day: day
    case .week: day.startOfWeek(firstWeekday: firstWeekday)
    case .month: day.startOfMonth
    case .year: day.startOfYear
    }
  }
}

/// Splits rows into groups: every option, status part or check box state in its own order whether a row has it or not, then the values that occur, smallest first,
/// and the rows without a value last.
struct RowGrouping {
  let rule: GroupingRule
  /// The options of the grouped property in order; empty for another field.
  let options: [OptionRecord]
  let type: PropertyType?
  let groupsByStatus: Bool
  let order: ValueOrder
  let firstWeekday: Int

  func groups(of rows: [Int], values: [ComputedValue]) -> [(key: RowGroup.Key, rows: [Int])] {
    let statuses = groupsByStatus && type == .status ? Dictionary(uniqueKeysWithValues: options.map { ($0.id, $0.group ?? .todo) }) : nil
    var members = [RowGroup.Key: [Int]]()
    for (row, value) in zip(rows, values) {
      var seen = Set<RowGroup.Key>()
      for item in value.items { if let key = key(of: item, statuses), seen.insert(key).inserted { members[key, default: []].append(row) } }
      if seen.isEmpty { members[.none, default: []].append(row) }
    }
    let fixed: [RowGroup.Key]
    if statuses != nil {
      fixed = StatusGroup.allCases.map { .status($0) }
    } else {
      fixed = type == .checkbox ? [.flag(false), .flag(true)] : options.map { .option($0.id) }
    }
    let known = Set(fixed + [.none])
    let found = members.keys.filter { !known.contains($0) }.sorted { first, second in
      let result = order.compare(first.value, second.value)
      return result == .orderedSame ? first.text < second.text : result == .orderedAscending
    }
    let needsNone = type != .checkbox || members[.none] != nil
    let keys = fixed + found + (needsNone ? [.none] : [])
    return keys.compactMap { key in
      let rows = members[key] ?? []
      return rows.isEmpty && rule.hidesEmpty ? nil : (key, rows)
    }
  }

  private func key(of item: ComputedValue, _ statuses: [OptionID: StatusGroup]?) -> RowGroup.Key? {
    switch item {
    case .options(let ids): return ids.first.flatMap { id in statuses.map { $0[id].map { .status($0) } } ?? .option(id) }
    case .flag(let flag): return .flag(flag)
    case .date(let date): return .date(rule.granularity.start(of: date.start, firstWeekday: firstWeekday), rule.granularity)
    case .pages(let ids): return ids.first.map { .page($0) }
    case .tags(let ids): return ids.first.map { .tag($0) }
    case .number(let number): return .number(number)
    case .text(let text):
      let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
      return name.isEmpty ? nil : .text(name)
    case .files(let files): return files.first.map { .text($0.name) }
    case .empty, .error, .list: return nil
    }
  }
}
