/// How a date is written out, in the letters date formats commonly use: `yyyy-MM-dd`, `EEEE, MMMM d`, `HH:mm`. Nil for a text that uses other letters, so that a
/// mistyped format is seen instead of printed.
struct DatePattern: Hashable, Sendable {
  enum Part: Hashable, Sendable {
    case literal(String)
    case field(Character, Int)
  }

  private static let widths: [Character: ClosedRange<Int>] = [
    "y": 1...4, "Y": 1...4, "Q": 1...1, "M": 1...4, "L": 1...4, "w": 1...2, "d": 1...2, "E": 1...4, "H": 1...2, "h": 1...2, "m": 1...2, "a": 1...1,
  ]

  let parts: [Part]

  init(parts: [Part]) {
    self.parts = parts
  }

  init?(_ text: String) {
    var parts = [Part]()
    var literal = ""
    var rest = Substring(text)
    func flushed() -> [Part] { literal.isEmpty ? parts : parts + [.literal(literal)] }
    while let next = rest.first {
      if next == "'" {
        guard let quoted = Self.quoted(&rest) else { return nil }
        literal += quoted
      } else if next.isASCII, next.isLetter {
        let run = rest.prefix { $0 == next }
        guard let widths = Self.widths[next], widths.contains(run.count) else { return nil }
        parts = flushed() + [.field(next, run.count)]
        literal = ""
        rest = rest.dropFirst(run.count)
      } else {
        literal.append(next)
        rest = rest.dropFirst()
      }
    }
    guard !parts.isEmpty else { return nil }
    self.parts = flushed()
  }

  func text(for value: DateValue, in language: TemplateLanguage) -> String {
    let first = text(for: value.start, minute: value.startMinute ?? 0, in: language)
    guard let end = value.end else { return first }
    return first + " – " + text(for: end, minute: value.endMinute ?? 0, in: language)
  }

  private func text(for day: CivilDate, minute: Int, in language: TemplateLanguage) -> String {
    parts.map { part in
      switch part {
      case .literal(let text): text
      case .field(let letter, let width): Self.text(of: letter, width, for: day, minute: minute, in: language)
      }
    }.joined()
  }

  private static func text(of letter: Character, _ width: Int, for day: CivilDate, minute: Int, in language: TemplateLanguage) -> String {
    switch letter {
    case "y": year(day.year, width)
    case "Y": year(day.isoWeek.year, width)
    case "Q": String((day.month + 2) / 3)
    case "M": width > 2 ? name(width == 3 ? language.shortMonths : language.months, day.month) : padded(day.month, width)
    case "L": width > 2 ? name(width == 3 ? language.shortMonths : language.standaloneMonths, day.month) : padded(day.month, width)
    case "w": padded(day.isoWeek.week, width)
    case "d": padded(day.day, width)
    case "E": name(width == 4 ? language.weekdays : language.shortWeekdays, day.isoWeekday)
    case "H": padded(minute / 60, width)
    case "h": padded((minute / 60 + 11) % 12 + 1, width)
    case "m": padded(minute % 60, width)
    default: minute < 12 * 60 ? language.morning : language.afternoon
    }
  }

  private static func year(_ year: Int, _ width: Int) -> String { padded(width == 2 ? year % 100 : year, width) }

  private static func name(_ names: [String], _ number: Int) -> String { names.indices.contains(number - 1) ? names[number - 1] : String(number) }

  private static func padded(_ number: Int, _ width: Int) -> String {
    let text = String(number)
    return String(repeating: "0", count: max(width - text.count, 0)) + text
  }

  /// The text between two quotes; two quotes in a row are one quote.
  private static func quoted(_ rest: inout Substring) -> String? {
    rest = rest.dropFirst()
    if rest.first == "'" {
      rest = rest.dropFirst()
      return "'"
    }
    var text = ""
    while let next = rest.popFirst() {
      guard next == "'" else {
        text.append(next)
        continue
      }
      guard rest.first == "'" else { return text }
      text.append("'")
      rest = rest.dropFirst()
    }
    return nil
  }
}

extension CivilDate {
  /// The week of ISO 8601, which starts on Monday and belongs to the year its Thursday is in.
  var isoWeek: (year: Int, week: Int) {
    let thursday = adding(days: 4 - isoWeekday)
    return (thursday.year, (thursday.dayNumber - thursday.startOfYear.dayNumber) / 7 + 1)
  }
}
