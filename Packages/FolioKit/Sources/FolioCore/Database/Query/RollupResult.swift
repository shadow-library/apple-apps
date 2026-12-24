import Foundation
import ShadowCore

extension ComputedValue {
  /// The single things a value holds: the elements of a list, and each option, page, tag or file.
  var items: [ComputedValue] {
    switch self {
    case .empty: []
    case .text(let text): text.isEmpty ? [] : [self]
    case .number, .flag, .date, .error: [self]
    case .options(let ids): ids.map { .options([$0]) }
    case .pages(let ids): ids.map { .pages([$0]) }
    case .tags(let ids): ids.map { .tags([$0]) }
    case .files(let files): files.map { .files([$0]) }
    case .list(let values): values.flatMap(\.items)
    }
  }

  /// The value, or the elements of a list as they are.
  var elements: [ComputedValue] {
    guard case .list(let values) = self else { return isEmpty ? [] : [self] }
    return values.flatMap(\.elements)
  }
}

extension RollupFunction {
  /// One value for many, each of them one row's. Nothing to work with gives an empty value, never a zero, and an error among numbers or dates is passed on rather
  /// than left out of a total. Shares are fractions of one.
  func result(over values: [ComputedValue]) -> ComputedValue {
    switch self {
    case .showAll: return Self.list(values.flatMap(\.elements))
    case .showUnique:
      var seen = Set<ComputedValue>()
      return Self.list(values.flatMap(\.items).filter { seen.insert($0).inserted })
    case .countAll: return .number(Decimal(values.count))
    case .countValues: return .number(Decimal(values.count { !$0.isEmpty }))
    case .countUnique: return .number(Decimal(Set(values.flatMap(\.items)).count))
    case .countEmpty: return .number(Decimal(values.count(where: \.isEmpty)))
    case .percentEmpty: return Self.share(values.count(where: \.isEmpty), of: values.count)
    case .percentFilled: return Self.share(values.count { !$0.isEmpty }, of: values.count)
    case .percentChecked: return Self.share(values.count { $0 == .flag(true) }, of: values.count)
    case .sum, .average, .median, .minimum, .maximum, .range, .earliest, .latest: return measure(values.flatMap(\.elements))
    }
  }

  private func measure(_ values: [ComputedValue]) -> ComputedValue {
    if let error = values.first(where: { if case .error = $0 { true } else { false } }) { return error }
    let dates = values.compactMap { if case .date(let date) = $0 { date } else { nil } }
    let numbers = values.compactMap { if case .number(let number) = $0 { number } else { nil } }
    switch self {
    case .earliest: return dates.min { ($0.start, $0.startMinute ?? 0) < ($1.start, $1.startMinute ?? 0) }.map { .date(DateValue($0.start, minute: $0.startMinute)) } ?? .empty
    case .latest: return dates.map(\.lastPoint).max().map { .date($0) } ?? .empty
    case .minimum where numbers.isEmpty: return RollupFunction.earliest.measure(values)
    case .maximum where numbers.isEmpty: return RollupFunction.latest.measure(values)
    case .range where numbers.isEmpty:
      guard let first = dates.map(\.start).min(), let last = dates.map(\.lastDay).max() else { return .empty }
      return .number(Decimal(last.dayNumber - first.dayNumber))
    default: break
    }
    guard let least = numbers.min(), let most = numbers.max() else { return .empty }
    switch self {
    case .sum: return .number(numbers.reduce(0, +))
    case .average: return .number(Self.quotient(numbers.reduce(0, +), numbers.count))
    case .median:
      let sorted = numbers.sorted()
      let middle = sorted.count / 2
      return .number(sorted.count.isMultiple(of: 2) ? Self.quotient(sorted[middle - 1] + sorted[middle], 2) : sorted[middle])
    case .minimum: return .number(least)
    case .maximum: return .number(most)
    default: return .number(most - least)
    }
  }

  private static func list(_ values: [ComputedValue]) -> ComputedValue { values.isEmpty ? .empty : .list(values) }

  private static func share(_ part: Int, of whole: Int) -> ComputedValue { whole == 0 ? .empty : .number(quotient(Decimal(part), whole, digits: 4)) }

  /// Rounded, since a third has no last digit and two devices have to agree on the one they stop at.
  private static func quotient(_ number: Decimal, _ count: Int, digits: Int = 10) -> Decimal {
    var exact = number / Decimal(count)
    var rounded = Decimal()
    NSDecimalRound(&rounded, &exact, digits, .plain)
    return rounded
  }
}

extension DateValue {
  /// The last day, with its time when it has one.
  var lastPoint: DateValue {
    guard let end, end >= start else { return DateValue(start, minute: startMinute) }
    return DateValue(end, minute: endMinute)
  }
}
