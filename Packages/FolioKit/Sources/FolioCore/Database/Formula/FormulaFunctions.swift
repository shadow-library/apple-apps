import Foundation

// What the functions give whose arguments are all worked out first. The parser has checked how many there are.
extension FormulaEvaluator {
  mutating func result(of function: FormulaFunction, _ arguments: [ComputedValue]) throws(FormulaFailure) -> ComputedValue {
    switch function {
    case .empty: return .flag(arguments[0].isEmpty)
    case .format: return try text(values.words(of: arguments[0]))
    case .length: return .number(Decimal(try length(of: arguments[0])))
    case .contains, .startsWith, .endsWith, .lower, .upper, .trim, .replace, .replaceAll, .split, .join, .substring, .repeat, .test, .match:
      return try textResult(of: function, arguments)
    case .toNumber, .round, .floor, .ceil, .abs, .sign, .sqrt, .pow, .mod: return try numberResult(of: function, arguments).map { .number($0) } ?? .empty
    case .min, .max, .sum, .mean, .median: return try measure(function, arguments)
    case .now: return .date(DateValue(values.row.today, minute: values.row.minute))
    case .today: return .date(DateValue(values.row.today))
    case .dateAdd, .dateSubtract, .dateBetween, .dateStart, .dateEnd, .dateRange, .year, .month, .day, .weekday, .week, .hour, .minute, .formatDate, .parseDate:
      return try dateResult(of: function, arguments)
    case .first, .last, .at, .slice, .sort, .reverse, .unique, .count, .flat, .includes, .concat: return try listResult(of: function, arguments)
    case .name:
      guard !arguments[0].isEmpty else { return .empty }
      guard values.names(of: arguments[0]) != nil else { throw FormulaFailure(.expectsPage) }
      return try text(values.words(of: arguments[0]))
    case .id:
      guard !arguments[0].isEmpty else { return .empty }
      guard case .pages(let pages) = arguments[0] else { throw FormulaFailure(.expectsPage) }
      return try text(pages.map(\.text).joined(separator: ", "))
    // These work their arguments out themselves and never come here.
    case .prop, .let, .lets, .if, .ifs, .ifError, .filter, .map, .some, .every, .find: throw FormulaFailure(.wrongArgumentCount)
    }
  }

  private func characters(_ value: ComputedValue) throws(FormulaFailure) -> [Character] { Array(try values.text(value)) }

  private func length(of value: ComputedValue) throws(FormulaFailure) -> Int {
    if case .text(let text) = value { return text.count }
    guard let items = values.items(of: value) else { throw FormulaFailure(.expectsText) }
    return items.count
  }

  private mutating func textResult(of function: FormulaFunction, _ arguments: [ComputedValue]) throws(FormulaFailure) -> ComputedValue {
    if function == .join {
      let separator = arguments.count > 1 ? try values.text(arguments[1]) : ", "
      return try joined(try values.list(arguments[0]), by: separator)
    }
    switch function {
    case .lower: return try text(try values.text(arguments[0]).lowercased())
    case .upper: return try text(try values.text(arguments[0]).uppercased())
    case .trim: return try text(try values.text(arguments[0]).trimmingCharacters(in: .whitespacesAndNewlines))
    default: break
    }
    let source = try characters(arguments[0])
    switch function {
    case .substring:
      guard let range = try range(arguments, of: source.count) else { return .empty }
      return try text(String(source[range]))
    case .repeat:
      guard let count = try values.whole(arguments[1]) else { return .empty }
      guard count >= 0 else { throw FormulaFailure(.argumentOutOfRange) }
      return try repeated(String(source), count)
    default: break
    }
    let part = try characters(arguments[1])
    switch function {
    case .contains: return .flag(part.isEmpty || !FormulaSearch.places(of: part, in: source, limit: 1).isEmpty)
    case .startsWith: return .flag(source.starts(with: part))
    case .endsWith: return .flag(source.reversed().starts(with: part.reversed()))
    case .replace, .replaceAll:
      let replacement = try values.text(arguments[2])
      let pieces = FormulaSearch.pieces(of: source, separatedBy: part, limit: function == .replace ? 1 : .max)
      return try joined(pieces.map { .text(String($0)) }, by: replacement, skippingEmpty: false)
    case .split:
      if source.isEmpty { return .list([]) }
      if part.isEmpty { return try list(source.map { .text(String($0)) }) }
      return try list(FormulaSearch.pieces(of: source, separatedBy: part).map { .text(String($0)) })
    default:
      let pieces = try FormulaPattern(String(part)).pieces(in: source) { count throws(FormulaFailure) in try self.spend(count) }
      guard function == .match else { return .flag(pieces != nil) }
      return try list((pieces ?? []).map { .text(String($0)) })
    }
  }

  private mutating func repeated(_ part: String, _ count: Int) throws(FormulaFailure) -> ComputedValue {
    let length = part.utf8.count
    guard length > 0 else { return .text("") }
    guard count <= FormulaLimits.textBytes / length else { throw FormulaFailure(.tooLarge) }
    return try text(String(repeating: part, count: count))
  }

  /// Stops as soon as the text is too large, since the same long text can stand in a list many times.
  private mutating func joined(_ items: [ComputedValue], by separator: String, skippingEmpty: Bool = true) throws(FormulaFailure) -> ComputedValue {
    var result = ""
    var isFirst = true
    try spend(through: items.count)
    for item in items {
      let words = values.words(of: item)
      if words.isEmpty, skippingEmpty { continue }
      if !isFirst { result += separator }
      isFirst = false
      result += words
      guard result.utf8.count <= FormulaLimits.textBytes else { throw FormulaFailure(.tooLarge) }
    }
    return try text(result)
  }

  /// The part from the second argument up to, and without, the third. A negative place counts from the end, and one past an end is that end.
  private func range(_ arguments: [ComputedValue], of count: Int) throws(FormulaFailure) -> Range<Int>? {
    func place(_ value: Int) -> Int { min(max(value < 0 ? count + value : value, 0), count) }
    let end = arguments.count > 2 ? try values.whole(arguments[2]) : nil
    guard let start = try values.whole(arguments[1]) else { return nil }
    guard let end else { return place(start)..<count }
    return place(start)..<max(place(start), place(end))
  }
}

extension FormulaEvaluator {
  private mutating func numberResult(of function: FormulaFunction, _ arguments: [ComputedValue]) throws(FormulaFailure) -> Decimal? {
    if function == .toNumber { return try number(from: arguments[0]) }
    guard let number = try values.number(arguments[0]) else {
      if arguments.count > 1 { _ = try values.number(arguments[1]) }
      return nil
    }
    switch function {
    case .floor: return FormulaNumber.floor(number)
    case .ceil: return FormulaNumber.ceiling(number)
    case .abs: return number.magnitude
    case .sign: return number.isZero ? 0 : number < 0 ? -1 : 1
    case .sqrt:
      try spend(FormulaNumber.Effort.root)
      return try FormulaNumber.root(number)
    case .round:
      let places = arguments.count > 1 ? try values.whole(arguments[1]) ?? 0 : 0
      guard (-FormulaNumber.places...FormulaNumber.places).contains(places) else { throw FormulaFailure(.argumentOutOfRange) }
      return try FormulaNumber.bounded(FormulaNumber.rounded(number, to: places))
    default:
      guard let second = try values.number(arguments[1]) else { return nil }
      try spend(function == .pow ? FormulaNumber.Effort.power : FormulaNumber.Effort.division)
      return function == .pow ? try FormulaNumber.power(number, second) : try FormulaNumber.remainder(number, second)
    }
  }

  private func number(from value: ComputedValue) throws(FormulaFailure) -> Decimal? {
    switch value {
    case .number, .empty: return try values.number(value)
    case .flag(let flag): return flag ? 1 : 0
    default:
      let text = try values.text(value).trimmingCharacters(in: .whitespacesAndNewlines)
      if text.isEmpty { return nil }
      guard let number = DecimalText.number(text) else { throw FormulaFailure(.notANumber) }
      return try FormulaNumber.bounded(number)
    }
  }

  /// Totals leave empty values out, and are empty when nothing is left, as a rollup's are.
  private func measure(_ function: FormulaFunction, _ arguments: [ComputedValue]) throws(FormulaFailure) -> ComputedValue {
    var numbers = [Decimal]()
    var dates = [DateValue]()
    var waiting = Array(arguments.reversed())
    while let value = waiting.popLast() {
      switch value {
      case .list(let items): waiting += items.reversed()
      case .date(let date) where function == .min || function == .max: dates.append(date)
      default: if let number = try values.number(value) { numbers.append(number) }
      }
    }
    guard dates.isEmpty else {
      guard numbers.isEmpty else { throw FormulaFailure(.notComparable) }
      return outermost(function, dates)
    }
    guard let first = numbers.first else { return .empty }
    switch function {
    case .min: return .number(numbers.reduce(first) { Swift.min($0, $1) })
    case .max: return .number(numbers.reduce(first) { Swift.max($0, $1) })
    case .median:
      numbers.sort()
      let middle = numbers.count / 2
      guard numbers.count.isMultiple(of: 2) else { return .number(numbers[middle]) }
      return .number(try FormulaNumber.quotient(try FormulaNumber.sum(numbers[middle - 1], numbers[middle]), 2))
    default:
      var total = Decimal(0)
      for number in numbers { total = try FormulaNumber.sum(total, number) }
      return .number(function == .sum ? total : try FormulaNumber.quotient(total, Decimal(numbers.count)))
    }
  }

  /// The earliest start or the latest end.
  private func outermost(_ function: FormulaFunction, _ dates: [DateValue]) -> ComputedValue {
    let points = dates.map { function == .min ? FormulaDates.start($0) : FormulaDates.end($0) ?? FormulaDates.start($0) }
    let point = function == .min ? points.min { $0.minutes < $1.minutes } : points.max { $0.minutes < $1.minutes }
    return point.map { .date(FormulaDates.value($0)) } ?? .empty
  }
}

extension FormulaEvaluator {
  private mutating func dateResult(of function: FormulaFunction, _ arguments: [ComputedValue]) throws(FormulaFailure) -> ComputedValue {
    if function == .parseDate {
      let text = try values.text(arguments[0])
      if text.allSatisfy(\.isWhitespace) { return .empty }
      guard let date = FormulaDates.date(in: text) else { throw FormulaFailure(.notADate) }
      return .date(date)
    }
    let first = try values.date(arguments[0])
    switch function {
    case .dateAdd, .dateSubtract:
      let amount = try values.whole(arguments[1])
      let unit = try unit(arguments[2])
      guard let first, let amount else { return .empty }
      return .date(try FormulaDates.adding(function == .dateAdd ? amount : -amount, unit, to: first))
    case .dateBetween:
      let second = try values.date(arguments[1])
      let unit = try unit(arguments[2])
      guard let first, let second else { return .empty }
      return .number(Decimal(FormulaDates.count(from: second, to: first, in: unit)))
    case .dateRange:
      let second = try values.date(arguments[1])
      guard let first, let second else { return .empty }
      let (start, end) = (FormulaDates.start(first), FormulaDates.end(second) ?? FormulaDates.start(second))
      let range = FormulaDates.value(start, end)
      guard end.day > start.day || (end.day == start.day && (end.minute ?? .max) >= (start.minute ?? 0)) else { throw FormulaFailure(.rangeReversed) }
      return .date(FormulaDates.end(range) == nil ? FormulaDates.value(start) : range)
    case .formatDate:
      let pattern = try values.text(arguments[1])
      var names = FormulaDateNames()
      if arguments.count > 2 { names.months = try dateNames(arguments[2], count: 12) ?? names.months }
      if arguments.count > 3 { names.weekdays = try dateNames(arguments[3], count: 7) ?? names.weekdays }
      guard let first else { return .empty }
      try spend(pattern.utf8.count)
      return try text(try FormulaDates.text(first, pattern: pattern, names: names))
    default:
      guard let first else { return .empty }
      return part(function, of: first)
    }
  }

  private func part(_ function: FormulaFunction, of date: DateValue) -> ComputedValue {
    let start = FormulaDates.start(date)
    switch function {
    case .dateStart: return .date(FormulaDates.value(start))
    case .dateEnd: return .date(FormulaDates.value(FormulaDates.end(date) ?? start))
    case .year: return .number(Decimal(start.day.year))
    case .month: return .number(Decimal(start.day.month))
    case .day: return .number(Decimal(start.day.day))
    case .weekday: return .number(Decimal(start.day.isoWeekday))
    case .week: return .number(Decimal(FormulaDates.week(of: start.day)))
    case .hour: return start.minute.map { .number(Decimal($0 / 60)) } ?? .empty
    default: return start.minute.map { .number(Decimal($0 % 60)) } ?? .empty
    }
  }

  private func unit(_ value: ComputedValue) throws(FormulaFailure) -> FormulaUnit {
    guard let unit = FormulaUnit(naming: try values.text(value)) else { throw FormulaFailure(.unknownUnit) }
    return unit
  }

  /// Nil for an empty list, which leaves the English names.
  private func dateNames(_ value: ComputedValue, count: Int) throws(FormulaFailure) -> [String]? {
    let items = try values.list(value)
    guard items.isEmpty || items.count == count else { throw FormulaFailure(.argumentOutOfRange) }
    var names = [String]()
    for item in items { names.append(try values.text(item)) }
    return names.isEmpty ? nil : names
  }
}

extension FormulaEvaluator {
  private mutating func listResult(of function: FormulaFunction, _ arguments: [ComputedValue]) throws(FormulaFailure) -> ComputedValue {
    let items = try values.list(arguments[0])
    switch function {
    case .first: return items.first ?? .empty
    case .last: return items.last ?? .empty
    case .at:
      guard let place = try values.whole(arguments[1]) else { return .empty }
      let index = place < 0 ? items.count + place : place
      return items.indices.contains(index) ? items[index] : .empty
    case .slice:
      guard let range = try range(arguments, of: items.count) else { return .empty }
      return try list(Array(items[range]))
    case .sort: return try list(try sorted(items, by: items))
    case .reverse: return try list(items.reversed())
    case .unique:
      var seen = Set<ComputedValue>()
      return try list(items.filter { seen.insert(identity(of: $0)).inserted })
    case .count: return .number(Decimal(items.count { !$0.isEmpty }))
    case .flat: return try list(items.flatMap { values.items(of: $0) ?? [$0] })
    case .includes:
      try spend(items.count * Self.weight(of: arguments[1]))
      return .flag(items.contains { values.areEqual($0, arguments[1]) == true })
    default:
      var all = items
      for argument in arguments.dropFirst() { all += try values.list(argument) }
      return try list(all)
    }
  }

  /// Values that read alike are one: an option and its name, and every kind of nothing.
  private func identity(of value: ComputedValue) -> ComputedValue {
    if value.isEmpty { return .empty }
    guard case .options = value else { return value }
    return .text(values.words(of: value))
  }

  /// By keys of one kind, from least to most, empty ones last and equal ones in the order they came in.
  mutating func sorted(_ items: [ComputedValue], by keys: [ComputedValue]) throws(FormulaFailure) -> [ComputedValue] {
    enum Place {
      case number(Decimal)
      case date(DateValue)
      case text(String)
      case flag(Bool)
    }
    var places = [(index: Int, place: Place)]()
    var length = 0
    for (index, key) in keys.enumerated() where !key.isEmpty {
      switch key {
      case .number(let number): places.append((index, .number(number)))
      case .date(let date): places.append((index, .date(date)))
      case .flag(let flag): places.append((index, .flag(flag)))
      default:
        guard FormulaValues.isWords(key) else { throw FormulaFailure(.notComparable) }
        let words = values.words(of: key)
        length += words.utf8.count
        places.append((index, .text(words)))
      }
      if let first = places.first, let last = places.last {
        switch (first.place, last.place) {
        case (.number, .number), (.date, .date), (.text, .text), (.flag, .flag): break
        default: throw FormulaFailure(.notComparable)
        }
      }
    }
    try spend(places.count + length / Self.stepLength * (Int.bitWidth - places.count.leadingZeroBitCount))
    let order = places.sorted { first, second in
      let result: ComparisonResult =
        switch (first.place, second.place) {
        case (.number(let first), .number(let second)): first == second ? .orderedSame : first < second ? .orderedAscending : .orderedDescending
        case (.date(let first), .date(let second)): first == second ? .orderedSame : first < second ? .orderedAscending : .orderedDescending
        case (.text(let first), .text(let second)): FormulaValues.order(first, second)
        case (.flag(let first), .flag(let second)): first == second ? .orderedSame : second ? .orderedAscending : .orderedDescending
        default: .orderedSame
        }
      return result == .orderedSame ? first.index < second.index : result == .orderedAscending
    }
    return order.map { items[$0.index] } + zip(items, keys).filter { $1.isEmpty }.map(\.0)
  }
}
