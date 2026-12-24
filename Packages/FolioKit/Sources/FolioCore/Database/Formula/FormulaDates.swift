import Foundation

/// The units dates are counted in. A formula names one in any case and with or without its last letter: "days" and "Day".
public enum FormulaUnit: String, CaseIterable, Hashable, Sendable {
  case years
  case quarters
  case months
  case weeks
  case days
  case hours
  case minutes

  init?(naming text: String) {
    let name = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard let unit = FormulaUnit(rawValue: name) ?? FormulaUnit(rawValue: name + "s") else { return nil }
    self = unit
  }

  /// How many months, days or minutes one of them is.
  fileprivate enum Length {
    case months(Int)
    case days(Int)
    case minutes(Int)
  }

  fileprivate var length: Length {
    switch self {
    case .years: .months(12)
    case .quarters: .months(3)
    case .months: .months(1)
    case .weeks: .days(7)
    case .days: .days(1)
    case .hours: .minutes(60)
    case .minutes: .minutes(1)
    }
  }
}

/// Reckoning with days and clock times that have no zone. A day without a time counts as midnight where a time is needed, and is compared by its day alone.
enum FormulaDates {
  /// One end of a date.
  struct Point: Hashable {
    var day: CivilDate
    var minute: Int?

    var minutes: Int { day.dayNumber * minutesInDay + (minute ?? 0) }
  }

  private static let minutesInDay = 24 * 60
  private static let arrow = "\u{2192}"

  static func start(_ date: DateValue) -> Point { Point(day: date.start, minute: date.startMinute) }

  /// Nil for a date that is no range. An end before the start, which two devices can make together, counts as none.
  static func end(_ date: DateValue) -> Point? {
    guard let day = date.end, day > date.start || (day == date.start && (date.endMinute ?? 0) > (date.startMinute ?? 0)) else { return nil }
    return Point(day: day, minute: date.endMinute)
  }

  static func value(_ start: Point, _ end: Point? = nil) -> DateValue { DateValue(start.day, minute: start.minute, end: end?.day, endMinute: end?.minute) }

  /// Two days are compared by day unless both have a time, so that something due today at nine is due today.
  private static func order(_ first: Point, _ second: Point) -> ComparisonResult {
    let hasTimes = first.minute != nil && second.minute != nil
    let (left, right) = hasTimes ? (first.minutes, second.minutes) : (first.day.dayNumber, second.day.dayNumber)
    return left == right ? .orderedSame : left < right ? .orderedAscending : .orderedDescending
  }

  /// By where they start.
  static func order(_ first: DateValue, _ second: DateValue) -> ComparisonResult { order(start(first), start(second)) }

  static func areEqual(_ first: DateValue, _ second: DateValue) -> Bool {
    guard order(first, second) == .orderedSame else { return false }
    switch (end(first), end(second)) {
    case (nil, nil): return true
    case (let first?, let second?): return order(first, second) == .orderedSame
    default: return false
    }
  }

  /// Moves both ends of a range. A month later is the same day of that month, or its last day when it is shorter.
  static func adding(_ amount: Int, _ unit: FormulaUnit, to date: DateValue) throws(FormulaFailure) -> DateValue {
    let start = try adding(amount, unit, to: start(date))
    guard let end = end(date) else { return value(start) }
    return value(start, try adding(amount, unit, to: end))
  }

  private static func adding(_ amount: Int, _ unit: FormulaUnit, to point: Point) throws(FormulaFailure) -> Point {
    switch unit.length {
    case .months(let count):
      let months = point.day.year * 12 + point.day.month - 1 + amount * count
      guard months >= CivilDate.years.lowerBound * 12, months < (CivilDate.years.upperBound + 1) * 12 else { throw FormulaFailure(.dateOutOfRange) }
      return Point(day: point.day.adding(months: amount * count), minute: point.minute)
    case .days(let count): return Point(day: try day(point.day.dayNumber + amount * count), minute: point.minute)
    case .minutes(let count):
      let minutes = point.minutes + amount * count
      let minute = ((minutes % minutesInDay) + minutesInDay) % minutesInDay
      return Point(day: try day((minutes - minute) / minutesInDay), minute: minute)
    }
  }

  private static func day(_ number: Int) throws(FormulaFailure) -> CivilDate {
    let day = CivilDate(dayNumber: number)
    guard day.dayNumber == number else { throw FormulaFailure(.dateOutOfRange) }
    return day
  }

  /// How many whole units lie between the starts of two dates, negative when the first is the earlier one. Adding that many to the earlier date never passes the later.
  static func count(from second: DateValue, to first: DateValue, in unit: FormulaUnit) -> Int {
    var (later, earlier) = (start(first), start(second))
    let isNegative = order(later, earlier) == .orderedAscending
    if isNegative { swap(&later, &earlier) }
    let count = wholeUnits(from: earlier, to: later, in: unit)
    return isNegative ? -count : count
  }

  private static func wholeUnits(from earlier: Point, to later: Point, in unit: FormulaUnit) -> Int {
    let hasTimes = earlier.minute != nil && later.minute != nil
    switch unit.length {
    case .minutes(let count): return (later.minutes - earlier.minutes) / count
    case .days(let count):
      let days = hasTimes ? (later.minutes - earlier.minutes) / minutesInDay : later.day.dayNumber - earlier.day.dayNumber
      return days / count
    case .months(let count):
      var months = (later.day.year - earlier.day.year) * 12 + later.day.month - earlier.day.month
      if order(Point(day: earlier.day.adding(months: months), minute: earlier.minute), later) == .orderedDescending { months -= 1 }
      return months / count
    }
  }

  /// The number of the week by ISO 8601: weeks start on Monday, and the first one holds the year's first Thursday.
  static func week(of day: CivilDate) -> Int {
    let thursday = day.adding(days: 4 - day.isoWeekday)
    return (thursday.dayNumber - thursday.startOfYear.dayNumber) / 7 + 1
  }

  /// `2026-03-09 09:30`, and a range with an arrow between. `date(in:)` reads all of it back.
  static func text(_ date: DateValue) -> String {
    func text(_ point: Point) -> String { point.day.description + (point.minute.map { " \(padded($0 / 60)):\(padded($0 % 60))" } ?? "") }
    return text(start(date)) + (end(date).map { " \(arrow) " + text($0) } ?? "")
  }

  private static func padded(_ number: Int, _ width: Int = 2) -> String {
    let text = String(number)
    return String(repeating: "0", count: max(width - text.count, 0)) + text
  }
}

/// Names for a date in words, from January and from Monday.
struct FormulaDateNames {
  var months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
  var weekdays = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
}

extension FormulaDates {
  /// What stands for a part of a date in a pattern, the longer ones first where one starts another. Other characters stand for themselves, and so does everything in
  /// square brackets.
  static let patternTokens = [
    "YYYY", "YY", "Q", "MMMM", "MMM", "MM", "M", "dddd", "ddd", "DD", "D", "WW", "W", "HH", "H", "hh", "h", "mm", "m", "A", "a",
  ]

  private static let shortNameLength = 3

  /// Both ends of a range, with an arrow between.
  static func text(_ date: DateValue, pattern: String, names: FormulaDateNames) throws(FormulaFailure) -> String {
    let first = try text(start(date), pattern: pattern, names: names)
    guard let end = end(date) else { return first }
    return first + " \(arrow) " + (try text(end, pattern: pattern, names: names))
  }

  /// Stops as soon as the text is too large, since a short pattern can ask for a long name many times.
  private static func text(_ point: Point, pattern: String, names: FormulaDateNames) throws(FormulaFailure) -> String {
    var result = ""
    var rest = Substring(pattern)
    while let character = rest.first {
      if character == "[", let close = rest.firstIndex(of: "]") {
        result += rest[rest.index(after: rest.startIndex)..<close]
        rest = rest[rest.index(after: close)...]
      } else if let token = patternTokens.first(where: { rest.hasPrefix($0) }) {
        result += part(token, of: point, names)
        rest = rest.dropFirst(token.count)
      } else {
        result.append(character)
        rest = rest.dropFirst()
      }
      guard result.utf8.count <= FormulaLimits.textBytes else { throw FormulaFailure(.tooLarge) }
    }
    return result
  }

  private static func part(_ token: String, of point: Point, _ names: FormulaDateNames) -> String {
    let day = point.day
    let (hour, minute) = ((point.minute ?? 0) / 60, (point.minute ?? 0) % 60)
    let clockHour = hour % 12 == 0 ? 12 : hour % 12
    switch token {
    case "YYYY": return padded(day.year, 4)
    case "YY": return padded(day.year % 100)
    case "Q": return String((day.month + 2) / 3)
    case "MMMM": return names.months[day.month - 1]
    case "MMM": return String(names.months[day.month - 1].prefix(shortNameLength))
    case "MM": return padded(day.month)
    case "M": return String(day.month)
    case "dddd": return names.weekdays[day.isoWeekday - 1]
    case "ddd": return String(names.weekdays[day.isoWeekday - 1].prefix(shortNameLength))
    case "DD": return padded(day.day)
    case "D": return String(day.day)
    case "WW": return padded(week(of: day))
    case "W": return String(week(of: day))
    case "HH": return padded(hour)
    case "H": return String(hour)
    case "hh": return padded(clockHour)
    case "h": return String(clockHour)
    case "mm": return padded(minute)
    case "m": return String(minute)
    case "A": return hour < 12 ? "AM" : "PM"
    default: return hour < 12 ? "am" : "pm"
    }
  }

  /// A date written year first, as `2026-03-09`, `2026/3/9 9:30` or two of them with an arrow or, in the form dates are stored in, a slash between. Other orders are not
  /// guessed, since 03/09 is a different day in different countries.
  static func date(in text: String) -> DateValue? {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if let date = DateValue(text) { return date }
    let parts = text.split(separator: "\u{2192}", omittingEmptySubsequences: false)
    guard parts.count <= 2, let first = parts.first.flatMap(point(in:)) else { return nil }
    guard parts.count == 2 else { return value(first) }
    return point(in: parts[1]).map { value(first, $0) }
  }

  private static func point(in text: Substring) -> Point? {
    let halves = text.split(maxSplits: 1) { $0 == "T" || $0.isWhitespace }
    guard let first = halves.first, let separator = first.first(where: { !$0.isNumber }), "-/.".contains(separator) else { return nil }
    let numbers = first.split(separator: separator, omittingEmptySubsequences: false).map { number(in: $0) }
    guard numbers.count == 3, first.prefix(while: { $0 != separator }).count == 4, let year = numbers[0], let month = numbers[1], let day = numbers[2],
      let date = CivilDate(year: year, month: month, day: day)
    else { return nil }
    guard halves.count == 2 else { return Point(day: date) }
    let time = halves[1].trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false).map { number(in: $0) }
    guard (2...3).contains(time.count), let hour = time[0], let minute = time[1], hour < 24, minute < 60, time.count == 2 || time[2].map({ $0 < 60 }) == true else { return nil }
    return Point(day: date, minute: hour * 60 + minute)
  }

  /// At most four plain digits.
  private static func number(in text: Substring) -> Int? {
    guard (1...4).contains(text.utf8.count), text.utf8.allSatisfy({ (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }) else { return nil }
    return Int(text)
  }
}
