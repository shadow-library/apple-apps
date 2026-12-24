import Foundation

/// A date as people and programs write it: `2026-03-09`, `March 9, 2026 9:30 AM`, `9 Mar 2026`, `09.03.2026`, `3/9/2026`, and ranges of them with an arrow or a dash between.
/// Which number of `3/9/2026` is the month cannot be told from one text, so that is asked for when the value is taken.
struct WrittenDate {
  enum Order: CaseIterable {
    case monthFirst
    case dayFirst
  }

  private struct Point {
    var year: Int
    /// The month and the day in the order they were written.
    var numbers: (Int, Int)
    /// Nil when the text does not say which is which.
    var order: Order?
    var time: Time?

    func day(_ order: Order) -> CivilDate? {
      switch self.order ?? order {
      case .monthFirst: CivilDate(year: year, month: numbers.0, day: numbers.1)
      case .dayFirst: CivilDate(year: year, month: numbers.1, day: numbers.0)
      }
    }
  }

  private struct Time {
    var minute: Int
    /// Minutes east of Greenwich, when the text names a zone by its offset.
    var offset: Int?
  }

  private var start: Point
  private var end: Point?

  init?(_ text: String) {
    guard text.utf8.count <= 100 else { return nil }
    var scanner = Scanner(text)
    guard let start = scanner.point() else { return nil }
    self.start = start
    scanner.skipSpaces()
    if scanner.take("→") || scanner.take("–") {
      scanner.skipSpaces()
      if let end = scanner.point() {
        self.end = end
      } else if start.time != nil, let time = scanner.time() {
        // Hours of one day name the day once.
        end = start
        end?.time = time
      } else {
        return nil
      }
    }
    scanner.skipSpaces()
    guard scanner.isAtEnd, Order.allCases.contains(where: { value($0) != nil }) else { return nil }
  }

  /// Whether the day depends on the order asked for.
  var isOpen: Bool { value(.monthFirst) != value(.dayFirst) }

  /// Nil when there is no such day in this order, or the end comes before the start. A time with an offset is moved to the clock of `zone`; without one it stays as
  /// it is written.
  func value(_ order: Order, zone: TimeZone? = nil) -> DateValue? {
    guard let first = Self.settled(start, order, zone) else { return nil }
    guard let end else { return DateValue(first.day, minute: first.minute) }
    guard let last = Self.settled(end, order, zone), (first.day, first.minute ?? 0) <= (last.day, last.minute ?? 24 * 60) else { return nil }
    return DateValue(first.day, minute: first.minute, end: last.day, endMinute: last.minute)
  }

  /// The one value of a text that leaves nothing open.
  static func value(of text: String, zone: TimeZone? = nil) -> DateValue? {
    if let value = DateValue(text) { return value }
    guard let date = WrittenDate(text), !date.isOpen else { return nil }
    return date.value(.monthFirst, zone: zone)
  }

  private static func settled(_ point: Point, _ order: Order, _ zone: TimeZone?) -> (day: CivilDate, minute: Int?)? {
    guard let day = point.day(order) else { return nil }
    guard let time = point.time, let offset = time.offset, let zone else { return (day, point.time?.minute) }
    let instant = Date(timeIntervalSince1970: Double(day.dayNumber) * 86_400 + Double(time.minute - offset) * 60)
    let local = CivilDate(instant, in: zone)
    let seconds = instant.timeIntervalSince1970 + Double(zone.secondsFromGMT(for: instant)) - Double(local.dayNumber) * 86_400
    return (local, min(max(Int(seconds / 60), 0), 24 * 60 - 1))
  }
}

extension WrittenDate {
  private static let months = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]
  private static let weekdays = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]

  private struct Scanner {
    private let characters: [Character]
    private var position = 0

    init(_ text: String) {
      characters = Array(text)
    }

    var isAtEnd: Bool { position >= characters.count }
    private var next: Character? { position < characters.count ? characters[position] : nil }

    mutating func skipSpaces() { while next?.isWhitespace ?? false { position += 1 } }

    mutating func take(_ character: Character) -> Bool {
      guard next == character else { return false }
      position += 1
      return true
    }

    private mutating func attempt<Value>(_ read: (inout Scanner) -> Value?) -> Value? {
      var copy = self
      guard let value = read(&copy) else { return nil }
      self = copy
      return value
    }

    /// Goes back when what was read is not what was meant.
    private mutating func skip(_ read: (inout Scanner) -> Bool) {
      var copy = self
      if read(&copy) { self = copy }
    }

    private mutating func number(digits: ClosedRange<Int>) -> Int? {
      var end = position
      while end < characters.count, characters[end].isASCII, characters[end].isNumber { end += 1 }
      guard digits.contains(end - position), let number = Int(String(characters[position..<end])) else { return nil }
      position = end
      return number
    }

    private mutating func word() -> String? {
      var end = position
      while end < characters.count, characters[end].isASCII, characters[end].isLetter { end += 1 }
      guard end > position else { return nil }
      defer { position = end }
      return String(characters[position..<end]).lowercased()
    }

    /// The place in a list of a name written in full or by its first letters.
    private static func index(of word: String, in names: [String]) -> Int? {
      if word == "sept" { return names.firstIndex(of: "september") }
      return word.count >= 3 ? names.firstIndex { $0 == word || (word.count == 3 && $0.hasPrefix(word)) } : nil
    }

    private mutating func month() -> Int? {
      attempt { scanner in
        guard let word = scanner.word(), let index = Self.index(of: word, in: WrittenDate.months) else { return nil }
        _ = scanner.take(".")
        return index + 1
      }
    }

    mutating func point() -> Point? {
      skip { scanner in
        guard let word = scanner.word(), Self.index(of: word, in: WrittenDate.weekdays) != nil else { return false }
        _ = scanner.take(".") || scanner.take(",")
        scanner.skipSpaces()
        return true
      }
      guard var point = attempt({ $0.yearFirst() }) ?? attempt({ $0.numeric() }) ?? attempt({ $0.dayThenMonth() }) ?? attempt({ $0.monthThenDay() }) else { return nil }
      point.time = attempt { scanner in
        let isSet = scanner.take("T")
        if !isSet {
          _ = scanner.take(",")
          guard scanner.next?.isWhitespace ?? false else { return nil }
          scanner.skipSpaces()
          scanner.skip { $0.word() == "at" }
          scanner.skipSpaces()
        }
        return scanner.time()
      }
      return point
    }

    private mutating func yearFirst() -> Point? {
      guard let year = number(digits: 4...4), let separator = next, "-/.".contains(separator), take(separator), let month = number(digits: 1...2), take(separator),
        let day = number(digits: 1...2)
      else { return nil }
      return Point(year: year, numbers: (month, day), order: .monthFirst)
    }

    /// Points stand only between day, month and year in that order.
    private mutating func numeric() -> Point? {
      guard let first = number(digits: 1...2), let separator = next, "-/.".contains(separator), take(separator), let second = number(digits: 1...2), take(separator),
        let year = number(digits: 4...4)
      else { return nil }
      return Point(year: year, numbers: (first, second), order: separator == "." ? .dayFirst : nil)
    }

    private mutating func dayThenMonth() -> Point? {
      guard let day = number(digits: 1...2) else { return nil }
      skipOrdinal()
      _ = take(".")
      guard skipJoint(), let month = month(), skipJoint(), let year = number(digits: 4...4) else { return nil }
      return Point(year: year, numbers: (month, day), order: .monthFirst)
    }

    private mutating func monthThenDay() -> Point? {
      guard let month = month(), skipJoint(), let day = number(digits: 1...2) else { return nil }
      skipOrdinal()
      guard skipJoint(), let year = number(digits: 4...4) else { return nil }
      return Point(year: year, numbers: (month, day), order: .monthFirst)
    }

    private mutating func skipOrdinal() { skip { ["st", "nd", "rd", "th"].contains($0.word()) } }

    private mutating func skipJoint() -> Bool {
      if take("-") { return true }
      let hasComma = take(",")
      let start = position
      skipSpaces()
      return hasComma || position > start
    }

    mutating func time() -> Time? {
      guard var hour = number(digits: 1...2) else { return nil }
      var minute = 0
      let hasMinutes = take(":")
      if hasMinutes {
        guard let value = number(digits: 2...2), value < 60 else { return nil }
        minute = value
        if take(":") {
          guard number(digits: 2...2) != nil else { return nil }
          if take(".") { _ = number(digits: 1...9) }
        }
      }
      var half: String?
      skip { scanner in
        scanner.skipSpaces()
        half = scanner.word().flatMap { $0 == "am" || $0 == "pm" ? $0 : nil }
        return half != nil
      }
      if let half {
        guard (1...12).contains(hour) else { return nil }
        hour = hour % 12 + (half == "pm" ? 12 : 0)
      } else if !hasMinutes {
        return nil
      }
      guard hour < 24 else { return nil }
      let offset = attempt { $0.offset() }
      // A zone's name says nothing this app keeps: nine o'clock stays nine o'clock.
      skip { scanner in
        scanner.skipSpaces()
        guard scanner.take("(") else { return false }
        while let next = scanner.next, next != ")" { scanner.position += 1 }
        return scanner.take(")")
      }
      return Time(minute: hour * 60 + minute, offset: offset)
    }

    private mutating func offset() -> Int? {
      if take("Z") { return 0 }
      let isWest = next == "-"
      guard take("+") || take("-"), let hours = number(digits: 2...4) else { return nil }
      if hours > 99 { return (hours / 100 * 60 + hours % 100) * (isWest ? -1 : 1) }
      let minutes = take(":") ? number(digits: 2...2) : 0
      return minutes.map { (hours * 60 + $0) * (isWest ? -1 : 1) }
    }
  }
}
