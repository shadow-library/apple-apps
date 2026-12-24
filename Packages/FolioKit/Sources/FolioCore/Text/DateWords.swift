import Foundation

/// Dates as the owner types them after an `@`: `tomorrow`, `next friday`, `mar 9`, `in 3 days`, `9/3`, each with or without a time such as `9am` or `14:30`.
/// English words are always understood, and the names of months and weekdays in the owner's language beside them.
public struct DateWords: Sendable {
  private let today: CivilDate
  private let months: [[String]]
  private let weekdays: [[String]]
  private let isDayFirst: Bool

  public init(today: CivilDate, locale: Locale = .current) {
    self.today = today
    var calendar = Calendar(identifier: .gregorian)
    var english = calendar
    calendar.locale = locale
    english.locale = Locale(identifier: "en_US_POSIX")
    func names(_ count: Int, _ keys: [KeyPath<Calendar, [String]>]) -> [[String]] {
      (0..<count).map { index in
        [english, calendar].flatMap { calendar in keys.compactMap { calendar[keyPath: $0].indices.contains(index) ? Self.folded(calendar[keyPath: $0][index]) : nil } }
      }
    }
    months = names(12, [\.monthSymbols, \.shortMonthSymbols, \.standaloneMonthSymbols, \.shortStandaloneMonthSymbols])
    // A calendar begins its lists with Sunday, a `CivilDate` its week with Monday.
    let fromSunday = names(7, [\.weekdaySymbols, \.shortWeekdaySymbols, \.standaloneWeekdaySymbols, \.shortStandaloneWeekdaySymbols])
    weekdays = Array(fromSunday[1...]) + [fromSunday[0]]
    let order = DateFormatter.dateFormat(fromTemplate: "Md", options: 0, locale: locale) ?? "M/d"
    isDayFirst = (order.firstIndex(of: "d") ?? order.endIndex) < (order.firstIndex(of: "M") ?? order.endIndex)
  }

  /// Nil for words that name no day. A day without a year is one that passed not long ago, or else the next one ahead.
  public func date(in text: String) -> DateValue? {
    guard text.utf8.count <= 60 else { return nil }
    if let value = DateValue(text.trimmingCharacters(in: .whitespaces)) { return value }
    let words = Self.folded(text).split { $0.isWhitespace || $0 == "," }.map(String.init)
    guard !words.isEmpty else { return nil }
    if let day = day(words) { return DateValue(day) }
    for count in 1...min(3, words.count) {
      let ways = [(Array(words.suffix(count)), Array(words.dropLast(count))), (Array(words.prefix(count)), Array(words.dropFirst(count)))]
      for (clock, rest) in ways {
        guard let minute = Self.minute(clock) else { continue }
        if rest.isEmpty { return DateValue(today, minute: minute) }
        if let day = day(rest) { return DateValue(day, minute: minute) }
      }
    }
    return nil
  }

  private func day(_ written: [String]) -> CivilDate? {
    let words = written.filter { $0 != "on" && $0 != "the" && $0 != "of" }
    switch words.count {
    case 1: return relative(words[0]) ?? weekday(words[0]).map { ahead($0) } ?? numeric(words[0])
    case 2: return shifted(words) ?? named(words, year: nil)
    case 3: return shifted(words) ?? Self.year(words[2]).flatMap { named(Array(words.prefix(2)), year: $0) }
    default: return nil
    }
  }

  private func relative(_ word: String) -> CivilDate? {
    switch word {
    case "today", "now": today
    case "tomorrow", "tmrw": today.adding(days: 1)
    case "yesterday": today.adding(days: -1)
    default: nil
    }
  }

  /// `next friday` is the one in the week after this one, `last friday` the latest that has passed.
  private func shifted(_ words: [String]) -> CivilDate? {
    if words.count == 2, let step = ["this": 0, "next": 1, "last": -1][words[0]] {
      if let day = weekday(words[1]) {
        if step < 0 { return today.adding(days: -((today.isoWeekday - day + 6) % 7 + 1)) }
        return today.startOfWeek(firstWeekday: 1).adding(days: step * 7 + day - 1)
      }
      return step == 0 ? nil : moved(step, words[1])
    }
    if words.count == 3, words[0] == "in" { return Self.number(words[1]).flatMap { moved($0, words[2]) } }
    if words.count == 3, words[2] == "ago" { return Self.number(words[0]).flatMap { moved(-$0, words[1]) } }
    return words.count == 2 ? Self.number(words[0]).flatMap { moved($0, words[1]) } : nil
  }

  private func moved(_ count: Int, _ unit: String) -> CivilDate? {
    switch unit {
    case "day", "days": today.adding(days: count)
    case "week", "weeks": today.adding(days: count * 7)
    case "month", "months": today.adding(months: count)
    case "year", "years": today.adding(months: count * 12)
    default: nil
    }
  }

  private func ahead(_ weekday: Int) -> CivilDate { today.adding(days: (weekday - today.isoWeekday + 6) % 7 + 1) }

  /// `mar 9` and `9 mar`.
  private func named(_ words: [String], year: Int?) -> CivilDate? {
    if let month = month(words[0]), let day = Self.dayNumber(words[1]) { return settled(month, day, year) }
    if let month = month(words[1]), let day = Self.dayNumber(words[0]) { return settled(month, day, year) }
    return nil
  }

  /// `3/9`, `3/9/2027` and `9.3.`; with periods the day always comes first, and `9.3` alone is a number.
  private func numeric(_ word: String) -> CivilDate? {
    guard let separator: Character = word.contains("/") ? "/" : word.contains(".") ? "." : nil else { return nil }
    let parts = word.split(separator: separator)
    guard (2...3).contains(parts.count), separator == "/" || parts.count == 3 || word.hasSuffix("."), let first = Int(parts[0]), let second = Int(parts[1]) else { return nil }
    let year = parts.count == 3 ? Self.year(String(parts[2])) : nil
    guard parts.count == 2 || year != nil else { return nil }
    let dayFirst = separator == "." || isDayFirst
    return settled(dayFirst ? second : first, dayFirst ? first : second, year) ?? (separator == "/" ? settled(dayFirst ? first : second, dayFirst ? second : first, year) : nil)
  }

  private func settled(_ month: Int, _ day: Int, _ year: Int?) -> CivilDate? {
    if let year { return CivilDate(year: year, month: month, day: day) }
    // Eight years hold a leap day even around the turn of a century.
    return ((today.year - 1)...(today.year + 8)).lazy.compactMap { CivilDate(year: $0, month: month, day: day) }.first { day in
      day >= today.adding(months: day.year == today.year ? -3 : -1)
    }
  }

  private func month(_ word: String) -> Int? { Self.place(of: word, in: months) }
  private func weekday(_ word: String) -> Int? { Self.place(of: word, in: weekdays) }

  /// One for the first; a name can be cut short to three letters.
  private static func place(of word: String, in names: [[String]]) -> Int? {
    let word = word.hasSuffix(".") ? String(word.dropLast()) : word
    guard !word.isEmpty, word.contains(where: \.isLetter) else { return nil }
    if let exact = names.firstIndex(where: { $0.contains { $0 == word || $0 == word + "." } }) { return exact + 1 }
    guard word.count >= 3 else { return nil }
    let found = names.indices.filter { names[$0].contains { $0.hasPrefix(word) } }
    return found.count == 1 ? found[0] + 1 : nil
  }

  private static func number(_ word: String) -> Int? {
    if word == "a" || word == "an" { return 1 }
    if let index = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"].firstIndex(of: word) { return index + 1 }
    return digits(word, 1...4)
  }

  private static func dayNumber(_ word: String) -> Int? {
    let ending = ["st", "nd", "rd", "th", "."].first { word.hasSuffix($0) }
    return digits(String(word.dropLast(ending?.count ?? 0)), 1...2)
  }

  private static func year(_ word: String) -> Int? {
    guard let number = digits(word, 2...4), word.count != 3 else { return nil }
    return word.count == 2 ? 2000 + number : number
  }

  private static func digits(_ word: String, _ lengths: ClosedRange<Int>) -> Int? {
    guard lengths.contains(word.utf8.count), word.utf8.allSatisfy({ (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }) else { return nil }
    return Int(word)
  }

  /// Minutes since midnight: `9am`, `9:30 pm`, `14:30`, `at 9`, `noon`.
  private static func minute(_ words: [String]) -> Int? {
    var rest = words
    let isAnnounced = rest.count > 1 && rest[0] == "at"
    if isAnnounced { rest.removeFirst() }
    var clock = rest.joined().replacingOccurrences(of: ".m.", with: "m")
    if clock == "noon" { return 12 * 60 }
    if clock == "midnight" { return 0 }
    let half = ["am", "pm"].first { clock.hasSuffix($0) }
    if half != nil { clock.removeLast(2) }
    let parts = clock.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
    guard (1...2).contains(parts.count), isAnnounced || half != nil || parts.count == 2, let hour = digits(parts[0], 1...2) else { return nil }
    let minute = parts.count == 2 ? digits(parts[1], 2...2) : 0
    guard let minute, minute < 60 else { return nil }
    guard let half else { return hour < 24 ? hour * 60 + minute : nil }
    return (1...12).contains(hour) ? (hour % 12 + (half == "pm" ? 12 : 0)) * 60 + minute : nil
  }

  private static func folded(_ text: String) -> String { text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil) }
}
