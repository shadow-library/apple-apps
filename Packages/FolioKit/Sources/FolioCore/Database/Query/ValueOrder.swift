import Foundation
import ShadowCore

/// One order for values of every shape: options as the owner ordered them, text by the rules of one fixed language, pages and tags by name. Empty values and errors
/// have no place in it; a sort puts them last whichever way it runs.
struct ValueOrder {
  let names: ValueNames
  let locale: Locale

  static func isSortable(_ value: ComputedValue) -> Bool {
    if case .error = value { return false }
    return !value.isEmpty
  }

  func compare(_ first: ComputedValue, _ second: ComputedValue) -> ComparisonResult {
    switch (first, second) {
    case (.text(let first), .text(let second)): return compare(first, second)
    case (.number(let first), .number(let second)): return Self.compare(first, second)
    case (.date(let first), .date(let second)): return Self.compare(first, second)
    case (.flag(let first), .flag(let second)): return Self.compare(first ? 1 : 0, second ? 1 : 0)
    case (.options(let first), .options(let second)): return compare(first, second) { Self.compare(names.position(of: $0), names.position(of: $1)) }
    case (.pages(let first), .pages(let second)): return compare(first, second) { compare(names.page($0) ?? "", names.page($1) ?? "") }
    case (.tags(let first), .tags(let second)): return compare(first, second) { compare(names.tag($0) ?? "", names.tag($1) ?? "") }
    case (.files(let first), .files(let second)): return compare(first, second) { compare($0.name, $1.name) }
    case (.list(let first), .list(let second)): return compare(first, second, by: compare)
    default: return Self.compare(Self.place(of: first), Self.place(of: second))
    }
  }

  func compare(_ first: String, _ second: String) -> ComparisonResult {
    first.compare(second, options: [.caseInsensitive, .numeric, .widthInsensitive], range: nil, locale: locale)
  }

  private func compare<Element>(_ first: [Element], _ second: [Element], by order: (Element, Element) -> ComparisonResult) -> ComparisonResult {
    for (left, right) in zip(first, second) {
      let result = order(left, right)
      if result != .orderedSame { return result }
    }
    return Self.compare(first.count, second.count)
  }

  private static func compare<Value: Comparable>(_ first: Value, _ second: Value) -> ComparisonResult {
    first == second ? .orderedSame : first < second ? .orderedAscending : .orderedDescending
  }

  private static func place(of value: ComputedValue) -> Int {
    switch value {
    case .flag: 0
    case .number: 1
    case .date: 2
    case .text: 3
    case .options: 4
    case .pages: 5
    case .tags: 6
    case .files: 7
    case .list: 8
    case .empty, .error: 9
    }
  }

  /// `rows` by several fields, each later one deciding between rows the earlier ones find equal, and at last by the order they came in. `columns` hold a value for
  /// each row.
  func sorted(_ rows: [Int], by columns: [(values: [ComputedValue], isAscending: Bool)]) -> [Int] {
    guard !columns.isEmpty else { return rows }
    // Each column's values become whole numbers first, so that comparing text happens once for each column however many there are.
    let places = columns.map { column in placed(column.values).map { place in place.map { column.isAscending ? $0 : -$0 } ?? Int.max } }
    let order = rows.indices.sorted { first, second in
      for column in places where column[first] != column[second] { return column[first] < column[second] }
      return first < second
    }
    return order.map { rows[$0] }
  }

  private func placed(_ values: [ComputedValue]) -> [Int?] {
    let sortable = values.indices.filter { Self.isSortable(values[$0]) }.sorted { compare(values[$0], values[$1]) == .orderedAscending }
    var places = [Int?](repeating: nil, count: values.count)
    var place = 0
    for (position, index) in sortable.enumerated() {
      if position > 0, compare(values[sortable[position - 1]], values[index]) != .orderedSame { place += 1 }
      places[index] = place
    }
    return places
  }
}
