import Foundation
import ShadowCore

/// Reads a stored value as the type its property has now. It never fails: a value that says nothing in the new type is empty, and comes back with the old type.
public enum CellConversion {
  /// `options` are the property's own, kept while it has another type; `pageTitle` names related pages for a property that became text.
  public static func value(
    of cell: CellValue?, as type: PropertyType, options: [OptionRecord] = [], pageTitle: (PageID) -> String? = { _ in nil }
  ) -> ComputedValue {
    value(of: cell, as: type, options: OptionList(options), pageTitle: pageTitle)
  }

  static func value(of cell: CellValue?, as type: PropertyType, options: OptionList, pageTitle: (PageID) -> String? = { _ in nil }) -> ComputedValue {
    guard !type.isComputed else { return .empty }
    guard let cell else { return type == .checkbox ? .flag(false) : .empty }
    if case .unknown = cell { return .unsupported }
    switch type {
    case .text, .email, .phone: return .words(plainText(of: cell, options: options, pageTitle: pageTitle))
    case .url: return .words(address(in: cell) ?? plainText(of: cell, options: options, pageTitle: pageTitle))
    case .number: return number(of: cell, options: options).map { .number($0) } ?? .empty
    case .select, .status: return .choices(Array(choices(of: cell, options: options, splitting: false).prefix(1)))
    case .multiSelect: return .choices(choices(of: cell, options: options, splitting: true))
    case .date:
      if case .date(let date) = cell { return .date(date) }
      guard case .text(let text) = cell else { return .empty }
      return date(in: text.plain).map { .date($0) } ?? .empty
    case .checkbox: return .flag(flag(of: cell, options: options))
    case .files:
      guard case .files(let files) = cell, !files.isEmpty else { return .empty }
      return .files(files)
    case .relation:
      guard case .relation(let pages) = cell, !pages.isEmpty else { return .empty }
      return .pages(pages)
    case .rollup, .formula, .createdTime, .editedTime: return .empty
    }
  }

  /// The words of a value of any type, the same in every language: a converted value has to be equal on every device.
  static func plainText(of cell: CellValue, options: OptionList, pageTitle: (PageID) -> String? = { _ in nil }) -> String {
    switch cell {
    case .text(let text): text.plain
    case .number(let number): DecimalText.string(number)
    case .option(let id): options[id]?.name ?? ""
    case .options(let ids): ids.compactMap { options[$0]?.name }.joined(separator: ", ")
    case .date(let date): date.text
    case .checkbox(let isOn): isOn ? "true" : ""
    case .url(let text), .email(let text), .phone(let text): text
    case .files(let files): files.map(\.name).joined(separator: ", ")
    case .relation(let pages): pages.compactMap(pageTitle).joined(separator: ", ")
    case .unknown: ""
    }
  }

  private static func address(in cell: CellValue) -> String? {
    guard case .text(let text) = cell else { return nil }
    for case .url(let address) in text.targets { return address }
    return nil
  }

  private static func number(of cell: CellValue, options: OptionList) -> Decimal? {
    switch cell {
    case .number(let number): number
    case .checkbox(let isOn): isOn ? 1 : 0
    case .text, .option, .options, .phone, .url, .email: number(in: plainText(of: cell, options: options))
    case .date, .files, .relation, .unknown: nil
    }
  }

  private static func flag(of cell: CellValue, options: OptionList) -> Bool {
    switch cell {
    case .checkbox(let isOn): isOn
    case .number(let number): number != 0
    case .text, .option, .options: flag(in: plainText(of: cell, options: options)) ?? false
    default: false
    }
  }

  private static func choices(of cell: CellValue, options: OptionList, splitting: Bool) -> [OptionID] {
    switch cell {
    case .option(let id): return options[id].map { [$0.id] } ?? []
    case .options(let ids): return ids.filter { options[$0] != nil }
    case .text, .number, .date, .checkbox, .url, .email, .phone:
      let text = plainText(of: cell, options: options)
      return splitting ? options.ids(in: text) : options.id(named: text).map { [$0] } ?? []
    case .files, .relation, .unknown: return []
    }
  }
}

extension ComputedValue {
  static func words(_ text: String) -> ComputedValue { text.isEmpty ? .empty : .text(text) }
  static func choices(_ ids: [OptionID]) -> ComputedValue { ids.isEmpty ? .empty : .options(ids) }
}

extension CellConversion {
  private static let trueWords: Set<String> = ["true", "yes", "y", "1", "x", "on", "done", "checked", "\u{2713}", "\u{2714}", "\u{2611}", "\u{2705}"]
  private static let falseWords: Set<String> = ["false", "no", "n", "0", "off", "unchecked", "\u{2610}", "\u{2717}", "\u{274C}"]

  /// Nil for a word that is neither.
  public static func flag(in text: String) -> Bool? {
    let word = text.trimmingCharacters(in: .whitespacesAndNewlines).replacing("\u{FE0F}", with: "").lowercased()
    if trueWords.contains(word) { return true }
    return falseWords.contains(word) ? false : nil
  }

  /// A date written year first, with an optional time and an optional end after an arrow. Other orders are ambiguous and are not guessed.
  public static func date(in text: String) -> DateValue? {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if let date = DateValue(text) { return date }
    let parts = text.split(separator: "\u{2192}", omittingEmptySubsequences: false)
    guard parts.count <= 2, let first = parts.first.flatMap(point(in:)) else { return nil }
    guard parts.count == 2 else { return DateValue(first.day, minute: first.minute) }
    guard let last = point(in: parts[1]) else { return nil }
    return DateValue(first.day, minute: first.minute, end: last.day, endMinute: last.minute)
  }

  private static func point(in text: Substring) -> (day: CivilDate, minute: Int?)? {
    guard let match = text.trimmingCharacters(in: .whitespaces).wholeMatch(of: /(\d{4})[-\/.](\d{1,2})[-\/.](\d{1,2})(?:[T, ]+(\d{1,2}):(\d{2})(?::\d{2})?)?/),
      let year = Int(match.1), let month = Int(match.2), let day = Int(match.3), let date = CivilDate(year: year, month: month, day: day)
    else { return nil }
    guard let hourText = match.4, let minuteText = match.5 else { return (date, nil) }
    guard let hour = Int(hourText), let minute = Int(minuteText), hour < 24, minute < 60 else { return nil }
    return (date, hour * 60 + minute)
  }

  /// A web address. One typed without a scheme gets one, as a browser gives it.
  public static func address(in text: String) -> String? {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return nil }
    let hasPort = text.wholeMatch(of: /(localhost|[^\/:]+\.[^\/:]+):\d+([\/?#].*)?/) != nil
    if !hasPort, text.wholeMatch(of: /[A-Za-z][A-Za-z0-9+.\-]*:.+/) != nil { return text }
    return text.contains(".") || text.hasPrefix("localhost") ? "https://" + text : nil
  }

  public static func email(in text: String) -> String? {
    var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if text.lowercased().hasPrefix("mailto:") { text = String(text.dropFirst("mailto:".count)) }
    return text.wholeMatch(of: /[^\s@]+@[^\s@]+/) == nil ? nil : text
  }

  public static func phone(in text: String) -> String? {
    var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if text.lowercased().hasPrefix("tel:") { text = String(text.dropFirst("tel:".count)) }
    return text.contains(where: \.isNumber) && !text.contains(where: \.isNewline) ? text : nil
  }

  /// A number with grouping, a currency sign or a percent sign around it; `12%` is 0.12. A locale settles what its own separators mean; without one a single comma
  /// is a decimal comma unless three digits follow it.
  public static func number(in text: String, locale: Locale? = nil) -> Decimal? {
    if locale == nil, let number = DecimalText.number(text) { return number }
    var body = [Character]()
    var isNegative = false
    var isPercent = false
    var isClosed = false
    for character in text.trimmingCharacters(in: .whitespacesAndNewlines) {
      if let digit = character.wholeNumberValue, (0...9).contains(digit), character.unicodeScalars.count == 1 {
        guard !isClosed else { return nil }
        body.append(Character(String(digit)))
      } else if character == "." || character == "," || character == "'" || character == "\u{2019}" {
        guard !isClosed else { return nil }
        body.append(character)
      } else if character == "-" || character == "\u{2212}" || character == "+" {
        guard body.isEmpty, !isNegative else { return exponent(text) }
        isNegative = character != "+"
      } else if character == "%" {
        guard !body.isEmpty, !isPercent else { return nil }
        isPercent = true
        isClosed = true
      } else if character.isWhitespace {
        if !body.isEmpty, !isClosed { body.append(" ") }
      } else if character.unicodeScalars.allSatisfy({ $0.properties.generalCategory == .currencySymbol }) {
        if !body.isEmpty { isClosed = true }
      } else {
        return exponent(text)
      }
    }
    while body.last == " " { body.removeLast() }
    guard let plain = settled(body, locale: locale), let number = DecimalText.number(plain) else { return nil }
    let signed = isNegative ? -number : number
    return isPercent ? signed / 100 : signed
  }

  private static func exponent(_ text: String) -> Decimal? { DecimalText.number(text.trimmingCharacters(in: .whitespacesAndNewlines)) }

  /// The digits with a point for the decimal separator and no grouping.
  private static func settled(_ body: [Character], locale: Locale?) -> String? {
    let points = body.filter { $0 == "." }.count
    let commas = body.filter { $0 == "," }.count
    let decimal: Character?
    if let own = locale?.decimalSeparator?.first, own == "." || own == ",", body.filter({ $0 == own }).count <= 1, let plain = settled(body, decimal: own) { return plain }
    switch (points, commas) {
    case (0, 0): decimal = nil
    case (1, 0): decimal = "."
    case (0, 1): decimal = body.count - (body.firstIndex(of: ",") ?? 0) == 4 && body.first != "," ? nil : ","
    case (0, _), (_, 0): decimal = nil
    default: decimal = body.last { $0 == "." || $0 == "," }
    }
    return settled(body, decimal: decimal)
  }

  private static func settled(_ body: [Character], decimal: Character?) -> String? {
    let split = decimal.flatMap { body.lastIndex(of: $0) }
    let whole = body[..<(split ?? body.count)]
    let fraction = split.map { body[($0 + 1)...] } ?? []
    guard fraction.allSatisfy(\.isNumber) else { return nil }
    let groups = whole.split(omittingEmptySubsequences: false) { !$0.isNumber }
    if groups.count > 1 {
      guard groups.last?.count == 3, (1...3).contains(groups[0].count), groups.dropFirst().allSatisfy({ (2...3).contains($0.count) }) else { return nil }
    }
    let digits = String(whole.filter(\.isNumber))
    guard !digits.isEmpty || !fraction.isEmpty else { return nil }
    return (digits.isEmpty ? "0" : digits) + (fraction.isEmpty ? "" : "." + String(fraction))
  }
}
