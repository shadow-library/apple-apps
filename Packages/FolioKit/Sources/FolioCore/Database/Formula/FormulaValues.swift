import Foundation

/// Reads values for the functions of a formula: what counts as text, a number or a list, and when two values are equal. An empty value fits everywhere. Nothing else is
/// converted unless a rule here says so, since a guess would show a wrong result as if it were right.
struct FormulaValues: Sendable {
  let row: FormulaRow

  private static let separator = ", "
  /// One language for everyone, so that every device sorts alike.
  private static let locale = Locale(identifier: "en_US")

  /// What the options, pages, tags or files of a value are called; nil for a value that has no names. What is gone has none.
  func names(of value: ComputedValue) -> [String]? {
    switch value {
    case .options(let ids): ids.compactMap(row.optionName)
    case .pages(let ids): ids.compactMap(row.pageTitle)
    case .tags(let ids): ids.compactMap(row.tagName)
    case .files(let files): files.map(\.name)
    default: nil
    }
  }

  /// Any value in words, the same in every language.
  func words(of value: ComputedValue) -> String {
    switch value {
    case .empty, .error: ""
    case .text(let text): text
    case .number(let number): FormulaNumber.text(number)
    case .flag(let flag): flag ? "true" : "false"
    case .date(let date): FormulaDates.text(date)
    case .options, .pages, .tags, .files: Self.joined(names(of: value) ?? [])
    case .list(let values): Self.joined(values.map { words(of: $0) })
    }
  }

  private static func joined(_ parts: [String]) -> String { parts.filter { !$0.isEmpty }.joined(separator: separator) }

  /// Whether adding it to something else joins the two as text.
  static func isWords(_ value: ComputedValue) -> Bool {
    switch value {
    case .text, .options, .pages, .tags, .files: true
    case .empty, .number, .flag, .date, .list, .error: false
    }
  }

  func text(_ value: ComputedValue) throws(FormulaFailure) -> String {
    guard value == .empty || Self.isWords(value) else { throw FormulaFailure(.expectsText) }
    return words(of: value)
  }

  func number(_ value: ComputedValue) throws(FormulaFailure) -> Decimal? {
    if case .number(let number) = value { return try FormulaNumber.bounded(number) }
    guard value.isEmpty else { throw FormulaFailure(.expectsNumber) }
    return nil
  }

  func whole(_ value: ComputedValue) throws(FormulaFailure) -> Int? {
    guard let number = try number(value) else { return nil }
    guard let whole = FormulaNumber.whole(number) else { throw FormulaFailure(.expectsWholeNumber) }
    return whole
  }

  func flag(_ value: ComputedValue) throws(FormulaFailure) -> Bool {
    if case .flag(let flag) = value { return flag }
    guard value.isEmpty else { throw FormulaFailure(.expectsFlag) }
    return false
  }

  func date(_ value: ComputedValue) throws(FormulaFailure) -> DateValue? {
    if case .date(let date) = value { return date }
    guard value.isEmpty else { throw FormulaFailure(.expectsDate) }
    return nil
  }

  func list(_ value: ComputedValue) throws(FormulaFailure) -> [ComputedValue] {
    guard let items = items(of: value) else { throw FormulaFailure(.expectsList) }
    return items
  }

  /// The items of a list, and each option, page, tag and file on its own; nil for a value that holds one thing.
  func items(of value: ComputedValue) -> [ComputedValue]? {
    switch value {
    case .list(let values): values
    case .options(let ids): ids.map { .options([$0]) }
    case .pages(let ids): ids.map { .pages([$0]) }
    case .tags(let ids): ids.map { .tags([$0]) }
    case .files(let files): files.map { .files([$0]) }
    case .empty: []
    case .text(let text): text.isEmpty ? [] : nil
    case .number, .flag, .date, .error: nil
    }
  }

  /// Nil for two values of different kinds, which no comparison makes sense of. All empty values are equal, and a name is equal to the one thing that has it.
  func areEqual(_ first: ComputedValue, _ second: ComputedValue) -> Bool? {
    if first.isEmpty || second.isEmpty { return first.isEmpty && second.isEmpty }
    switch (first, second) {
    case (.text(let first), .text(let second)): return first == second
    case (.number(let first), .number(let second)): return first == second
    case (.flag(let first), .flag(let second)): return first == second
    case (.date(let first), .date(let second)): return FormulaDates.areEqual(first, second)
    case (.pages(let first), .pages(let second)): return first == second
    case (.tags(let first), .tags(let second)): return Set(first) == Set(second)
    case (.files(let first), .files(let second)): return first == second
    case (.options(let first), .options(let second)):
      return Set(first) == Set(second) || first.compactMap(row.optionName).sorted() == second.compactMap(row.optionName).sorted()
    case (.text(let text), let other), (let other, .text(let text)): return names(of: other).map { $0 == [text] }
    case (.list, _), (_, .list):
      guard let first = items(of: first), let second = items(of: second) else { return nil }
      return first.count == second.count && zip(first, second).allSatisfy { areEqual($0, $1) == true }
    default: return nil
    }
  }

  /// How two values stand to each other; nil when either is empty, which is neither more nor less than anything.
  func order(_ first: ComputedValue, _ second: ComputedValue) throws(FormulaFailure) -> ComparisonResult? {
    if first.isEmpty || second.isEmpty { return nil }
    switch (first, second) {
    case (.number(let first), .number(let second)): return first == second ? .orderedSame : first < second ? .orderedAscending : .orderedDescending
    case (.date(let first), .date(let second)): return FormulaDates.order(first, second)
    default:
      guard Self.isWords(first), Self.isWords(second) else { throw FormulaFailure(.notComparable) }
      return Self.order(words(of: first), words(of: second))
    }
  }

  /// Without regard to case, and with the numbers in a text as numbers: "Item 9" comes before "item 10".
  static func order(_ first: String, _ second: String) -> ComparisonResult {
    first.compare(second, options: [.caseInsensitive, .numeric, .widthInsensitive], range: nil, locale: locale)
  }

  /// What a formula gives in the end: options become their names, since a choice means nothing away from its property, and everything without content is empty.
  func result(_ value: ComputedValue) -> ComputedValue {
    switch value {
    case _ where value.isEmpty: return .empty
    case .options:
      let words = words(of: value)
      return words.isEmpty ? .empty : .text(words)
    case .list(let values): return .list(values.map { result($0) })
    default: return value
    }
  }
}

/// How much a list holds, so that one built from others many times over is refused before it is as large as it says.
struct FormulaSize {
  private(set) var items = 0
  private var bytes = 0

  mutating func add(_ value: ComputedValue, level: Int = 1) throws(FormulaFailure) {
    items += 1
    switch value {
    case .text(let text): bytes += text.utf8.count
    case .options(let ids): items += ids.count
    case .pages(let ids): items += ids.count
    case .tags(let ids): items += ids.count
    case .files(let files): items += files.count
    case .list(let values):
      guard level < FormulaLimits.listLevels else { throw FormulaFailure(.tooLarge) }
      for value in values { try add(value, level: level + 1) }
    case .error(let code): throw FormulaFailure(code: code)
    case .empty, .number, .flag, .date: break
    }
    guard items <= FormulaLimits.listItems, bytes <= FormulaLimits.listBytes else { throw FormulaFailure(.tooLarge) }
  }
}
