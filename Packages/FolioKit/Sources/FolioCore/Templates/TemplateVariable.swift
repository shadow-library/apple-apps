import Foundation

/// What stands between `{{` and `}}`: a name, an argument after a colon, and filters after bars.
struct TemplateVariable: Hashable, Sendable {
  let name: String
  let argument: String?
  let filters: [String]

  init?(_ body: String) {
    let segments = body.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
    let head = segments[0].split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
    guard let name = head.first, FormKey.isWellFormed(name), !segments.dropFirst().contains("") else { return nil }
    self.name = FormKey.normalized(name)
    argument = head.count == 2 ? head[1] : nil
    filters = Array(segments.dropFirst())
  }
}

/// A place in a text a template changes when it is filled in, in UTF-16 offsets.
struct VariableToken: Hashable, Sendable {
  enum Kind: Hashable, Sendable {
    /// The backslash of `\{{`, which goes so that the braces stay.
    case escape
    case variable(String)
  }

  static let maximumLength = 400

  let range: Range<Int>
  let kind: Kind

  static func tokens(in units: [UInt16]) -> [VariableToken] {
    let (open, close, escape, newline) = (UInt16(ascii: "{"), UInt16(ascii: "}"), UInt16(ascii: "\\"), UInt16(ascii: "\n"))
    func pair(_ unit: UInt16, at index: Int) -> Bool { index + 1 < units.count && units[index] == unit && units[index + 1] == unit }
    var tokens = [VariableToken]()
    var index = 0
    while index < units.count {
      if units[index] == escape, pair(open, at: index + 1) {
        tokens.append(VariableToken(range: index..<(index + 1), kind: .escape))
        index += 3
        continue
      }
      guard pair(open, at: index), !pair(open, at: index + 1) else {
        index += 1
        continue
      }
      let start = index + 2
      let limit = min(units.count, start + maximumLength)
      var end = start
      while end < limit, !pair(close, at: end), !pair(open, at: end), units[end] != newline { end += 1 }
      guard end < limit, pair(close, at: end) else {
        index = end
        continue
      }
      tokens.append(VariableToken(range: index..<(end + 2), kind: .variable(String(decoding: units[start..<end], as: UTF16.self))))
      index = end + 2
    }
    return tokens
  }
}

extension UInt16 {
  fileprivate init(ascii scalar: Unicode.Scalar) { self = UInt16(UInt8(ascii: scalar)) }
}

/// What a variable stands for once a template is filled in, kept typed so that a date becomes a date mention and a number a number cell.
enum TemplateValue: Hashable, Sendable {
  case empty
  case text(String)
  case number(Decimal)
  case flag(Bool)
  /// A pattern writes the date out as text; without one it stays a date.
  case date(DateValue, DatePattern?)

  func text(in language: TemplateLanguage) -> String {
    switch self {
    case .empty: ""
    case .text(let text): text
    case .number(let number): DecimalText.string(number).replacingOccurrences(of: ".", with: language.decimalSeparator)
    case .flag(let isOn): isOn ? language.yes : language.no
    case .date(let date, let pattern): pattern?.text(for: date, in: language) ?? language.text(of: date)
    }
  }

  var isBlank: Bool {
    switch self {
    case .empty: true
    case .text(let text): text.allSatisfy(\.isWhitespace)
    case .flag(let isOn): !isOn
    case .number, .date: false
    }
  }

  /// Nil for a filter that is not known or does not fit.
  func applying(_ filter: String, in language: TemplateLanguage) -> TemplateValue? {
    let parts = filter.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
    switch (parts[0].lowercased(), parts.count) {
    case ("upper", 1): return mapText(in: language) { $0.uppercased() }
    case ("lower", 1): return mapText(in: language) { $0.lowercased() }
    case ("trim", 1): return mapText(in: language) { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    case ("default", 2):
      if case .flag = self { return self }
      return isBlank ? .text(parts[1].trimmingCharacters(in: .whitespaces)) : self
    default:
      guard let pattern = DatePattern(filter) else { return nil }
      switch self {
      case .date(let date, _): return .date(date, pattern)
      case .empty: return .empty
      case .text, .number, .flag: return nil
      }
    }
  }

  private func mapText(in language: TemplateLanguage, _ change: (String) -> String) -> TemplateValue {
    self == .empty ? .empty : .text(change(text(in: language)))
  }
}
