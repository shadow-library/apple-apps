import Foundation

/// What a column of texts holds, read as one type.
public struct ColumnReading: Hashable, Sendable {
  public enum Entry: Hashable, Sendable {
    /// Nothing was written there.
    case empty
    case value(CellValue)
    /// The names of options, one for a select or status and any number for a multi-select. The caller makes the options and puts their ids into the cell.
    case options([String])
    /// A text that is no value of the type. Nothing is guessed in its place.
    case unreadable
  }

  public var type: PropertyType
  /// The number format, the currency, and whether dates have times.
  public var config: PropertyConfig
  /// One for each text.
  public var entries: [Entry]
  /// Every option once, in the order of the texts.
  public var optionNames: [String]

  public var unreadableCount: Int { entries.count { $0 == .unreadable } }
}

/// Tells what a column of a CSV file holds. A column gets a type other than text only when every text in it is a value of that type, so that nothing is lost.
public enum ColumnTypeGuesser {
  public enum DayOrder: Hashable, Sendable {
    case monthFirst
    case dayFirst
  }

  public struct Options: Sendable {
    /// Whether `1,234` is a little more than one when nothing in the column says so; a file with semicolons between its cells is one where it is.
    public var prefersDecimalComma = false
    /// How to read `3/9/2026` when nothing in the column says so. Nil keeps such a column as text.
    public var dayOrder: DayOrder?
    /// Where a time with an offset, such as `09:30Z`, is moved to. Nil keeps the clock as it is written.
    public var zone: TimeZone?

    public init() {}
  }

  static let mostOptions = 50
  static let longestOption = 40

  public static func guess(_ texts: [String], options: Options = Options()) -> ColumnReading {
    let column = Column(texts)
    guard !column.filled.isEmpty else { return column.reading(.text, options) }
    for type in [PropertyType.checkbox, .number, .date, .url, .email, .phone] where column.isSure(type) {
      let reading = column.reading(type, options)
      if reading.unreadableCount == 0 { return reading }
    }
    if column.isTags { return column.reading(.multiSelect, options) }
    if column.isChoice { return column.reading(.select, options) }
    return column.reading(.text, options)
  }

  /// The column as a type the owner chose. For a computed type, files and relations there is nothing to read, so the texts are kept as text.
  public static func read(_ texts: [String], as type: PropertyType, options: Options = Options()) -> ColumnReading { Column(texts).reading(type, options) }
}

private struct Column {
  typealias Entry = ColumnReading.Entry

  let texts: [String]
  let filled: [String]

  init(_ texts: [String]) {
    self.texts = texts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    filled = self.texts.filter { !$0.isEmpty }
  }

  func reading(_ type: PropertyType, _ options: ColumnTypeGuesser.Options) -> ColumnReading {
    switch type {
    case .checkbox: simple(type) { Self.flag($0).map { .checkbox($0) } }
    case .number: numbers(options)
    case .date: dates(options)
    case .url: simple(type) { Self.isAddress($0) ? .url($0) : nil }
    case .email: simple(type) { Self.mail($0).map { .email($0) } }
    case .phone: simple(type) { Self.isPhone($0) ? .phone($0) : nil }
    case .select, .status: choices(type) { [$0] }
    case .multiSelect: choices(type, Self.parts)
    case .text, .files, .relation, .rollup, .formula, .createdTime, .editedTime: simple(.text) { .text(RichText($0)) }
    }
  }

  private func simple(_ type: PropertyType, _ value: (String) -> CellValue?) -> ColumnReading {
    ColumnReading(type: type, config: PropertyConfig(), entries: texts.map { $0.isEmpty ? .empty : value($0).map(Entry.value) ?? .unreadable }, optionNames: [])
  }

  private func choices(_ type: PropertyType, _ parts: (String) -> [String]) -> ColumnReading {
    var names = [String]()
    var seen = Set<String>()
    let entries = texts.map { text -> Entry in
      let parts = text.isEmpty ? [] : parts(text)
      for part in parts where seen.insert(part).inserted { names.append(part) }
      return parts.isEmpty ? .empty : .options(parts)
    }
    return ColumnReading(type: type, config: PropertyConfig(), entries: entries, optionNames: names)
  }

  // Guesses.

  /// Whether the texts can be meant as a type, before each is read.
  func isSure(_ type: PropertyType) -> Bool {
    switch type {
    case .checkbox:
      // An empty cell beside a no says something else than no, which a check box cannot.
      if filled.count < texts.count, filled.contains(where: { Self.flag($0) == false }) { return false }
      let words = Set(filled.prefix(200).map { $0.lowercased() })
      // One letter alone is a check mark only where the other cells are empty, and yes or no only beside the other.
      if words == ["x"] { return filled.count < texts.count }
      return words.isSubset(of: ["y", "n"]) ? words.count == 2 : !words.contains("x")
    // Most columns that are none of a type show it at once.
    case .date: return filled.prefix(20).allSatisfy { DateValue($0) != nil || WrittenDate($0) != nil }
    default: return Column(Array(filled.prefix(20))).reading(type, ColumnTypeGuesser.Options()).unreadableCount == 0
    }
  }

  /// Commas are between tags when the same tag stands beside different others.
  var isTags: Bool {
    guard filled.contains(where: { $0.utf8.contains(UInt8(ascii: ",")) }) else { return false }
    var texts = [String: Set<String>]()
    var count = 0
    for text in filled {
      let parts = Self.parts(text)
      guard !parts.isEmpty else { return false }
      for part in parts {
        guard Self.isName(part) else { return false }
        texts[part, default: []].insert(text)
        count += 1
      }
      guard texts.count <= ColumnTypeGuesser.mostOptions else { return false }
    }
    return texts.count * 2 <= count && texts.values.contains { $0.count > 1 }
  }

  var isChoice: Bool {
    guard filled.count >= 4 else { return false }
    var names = Set<String>()
    for text in filled {
      guard Self.isName(text) else { return false }
      names.insert(text)
      guard names.count <= ColumnTypeGuesser.mostOptions else { return false }
    }
    return names.count * 2 <= filled.count
  }

  private static func isName(_ text: String) -> Bool {
    text.utf8.count <= 4 * ColumnTypeGuesser.longestOption && text.count <= ColumnTypeGuesser.longestOption && !text.contains(where: \.isNewline)
  }

  private static func parts(_ text: String) -> [String] {
    var seen = Set<String>()
    return text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty && seen.insert($0).inserted }
  }

  // Values.

  private static let flags: [String: Bool] = [
    "true": true, "yes": true, "y": true, "x": true, "checked": true, "\u{2713}": true, "\u{2714}": true, "\u{2611}": true, "\u{2705}": true, "false": false, "no": false,
    "n": false, "unchecked": false, "\u{2610}": false, "\u{2717}": false, "\u{2718}": false, "\u{274C}": false,
  ]

  private static func flag(_ text: String) -> Bool? { text.utf8.count > 12 ? nil : flags[text.lowercased().replacing("\u{FE0F}", with: "")] }

  private static func isAddress(_ text: String) -> Bool {
    guard !text.contains(where: \.isWhitespace),
      let host = text.lowercased().split(separator: "/", omittingEmptySubsequences: true).dropFirst(MarkupAddress.isWeb(text) ? 1 : 0).first
    else { return false }
    return MarkupAddress.isWeb(text) ? text.contains("://") : host.hasPrefix("www.") && host.dropFirst(4).contains(".")
  }

  private static let separators = Array(",;<>()\"".utf8)

  private static func mail(_ text: String) -> String? {
    guard text.utf8.count <= 254, text.utf8.contains(UInt8(ascii: "@")) else { return nil }
    let address = text.utf8.prefix(7).elementsEqual("mailto:".utf8) ? String(text.dropFirst(7)) : text
    let parts = address.utf8.split(separator: UInt8(ascii: "@"), omittingEmptySubsequences: false)
    guard address.utf8.allSatisfy({ $0 > MarkupByte.space && !separators.contains($0) }), parts.count == 2, !parts[0].isEmpty, let dot = parts[1].lastIndex(of: UInt8(ascii: ".")),
      dot > parts[1].startIndex, parts[1][dot...].count > 2
    else { return nil }
    return address
  }

  /// Digits alone are a number or a code; what makes a phone number is how it is written.
  private static func isPhone(_ text: String) -> Bool {
    guard let first = text.utf8.first, MarkupByte.isDigit(first) || first == UInt8(ascii: "+") || first == UInt8(ascii: "("), text.utf8.count <= 32,
      text.wholeMatch(of: /[+(]?[0-9][0-9 ()\/.\u{A0}-]*[0-9]( ?(ext\.?|x) ?[0-9]{1,5})?/) != nil
    else { return false }
    let digits = text.prefix { $0 != "e" && $0 != "x" }.count { $0.isNumber }
    guard (7...15).contains(digits) else { return false }
    if text.hasPrefix("+") || text.hasPrefix("(") { return true }
    let isSpaced = text.contains { !$0.isNumber }
    return (isSpaced && text.hasPrefix("0") && !text.contains(".")) || text.prefixMatch(of: /(1[-. ])?[0-9]{3}[-. ][0-9]{3}[-. ][0-9]{4}( |$)/) != nil
  }

  private func numbers(_ options: ColumnTypeGuesser.Options) -> ColumnReading {
    let numbers = texts.map { $0.isEmpty ? nil : WrittenNumber($0) }
    let known = numbers.compactMap(\.self)
    let preferred: WrittenNumber.DecimalSign = options.prefersDecimalComma ? .comma : .point
    let other: WrittenNumber.DecimalSign = options.prefersDecimalComma ? .point : .comma
    let sign = known.count { $0.value(other) != nil } > known.count { $0.value(preferred) != nil } ? other : preferred
    let percents = known.count(where: \.isPercent)
    let currencies = Set(known.compactMap(\.currency))
    // Amounts of two currencies, or parts beside whole numbers, would lose what they are.
    let isMixed = currencies.count > 1 || (percents > 0 && percents < known.count)
    let entries = zip(texts, numbers).map { text, number -> Entry in
      if text.isEmpty { return .empty }
      return isMixed ? .unreadable : number?.value(sign).map { .value(.number($0)) } ?? .unreadable
    }
    var config = PropertyConfig()
    if let currency = currencies.first, currencies.count == 1 {
      config.numberStyle = .currency
      config.currency = currency
    } else if percents > 0 {
      config.numberStyle = .percent
    } else if known.contains(where: { $0.hasGroups(sign) }) {
      config.numberStyle = .grouped
    }
    // Zeros at the end say how exact the column is, and would be gone from the numbers.
    let decimals = Set(known.map { $0.decimals(sign) })
    if decimals.count == 1, let count = decimals.first, count > 0 { config.decimals = count }
    return ColumnReading(type: .number, config: config, entries: entries, optionNames: [])
  }

  private func dates(_ options: ColumnTypeGuesser.Options) -> ColumnReading {
    let dates = texts.map { text in text.isEmpty ? nil : DateValue(text).map(Written.settled) ?? WrittenDate(text).map(Written.open) }
    let open = dates.compactMap { if case .open(let date) = $0 { date } else { nil } }
    // One day after the twelfth settles the order for the whole column.
    let possible = WrittenDate.Order.allCases.filter { order in open.allSatisfy { $0.value(order) != nil } }
    let asked = options.dayOrder.map { $0 == .monthFirst ? WrittenDate.Order.monthFirst : .dayFirst }
    let order: WrittenDate.Order? = possible.count == 1 ? possible[0] : asked ?? (open.contains(where: \.isOpen) ? nil : .monthFirst)
    let entries = zip(texts, dates).map { text, date -> Entry in
      switch date {
      case .settled(let value): return .value(.date(value))
      case .open(let date): return (date.isOpen ? order : .monthFirst).flatMap { date.value($0, zone: options.zone) }.map { .value(.date($0)) } ?? .unreadable
      case nil: return text.isEmpty ? .empty : .unreadable
      }
    }
    var config = PropertyConfig()
    config.includesTime = entries.contains { if case .value(.date(let date)) = $0 { date.hasTime } else { false } }
    return ColumnReading(type: .date, config: config, entries: entries, optionNames: [])
  }

  private enum Written {
    case settled(DateValue)
    case open(WrittenDate)
  }
}
