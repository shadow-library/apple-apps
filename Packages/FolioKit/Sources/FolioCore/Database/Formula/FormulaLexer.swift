import Foundation

enum FormulaSymbol: Hashable, Sendable {
  case plus
  case minus
  case times
  case divide
  case percent
  case power
  case equal
  case notEqual
  case greater
  case greaterOrEqual
  case less
  case lessOrEqual
  case and
  case or
  case not
  case question
  case colon
  case comma
  case dot
  case open
  case close
  case openList
  case closeList
}

struct FormulaToken: Hashable, Sendable {
  enum Content: Hashable, Sendable {
    case number(Decimal)
    case text(String)
    case name(String)
    case symbol(FormulaSymbol)
  }

  let content: Content
  /// UTF-16 offsets into the source.
  let range: Range<Int>

  var symbol: FormulaSymbol? {
    guard case .symbol(let symbol) = content else { return nil }
    return symbol
  }

  var name: String? {
    guard case .name(let name) = content else { return nil }
    return name
  }

  var text: String? {
    guard case .text(let text) = content else { return nil }
    return text
  }

  /// `prop` in any case, the word before a property's name.
  var isProperty: Bool { name?.lowercased() == FormulaFunction.prop.rawValue }
}

/// Splits a formula into tokens, as far as the first fault. It reads scalars rather than characters, so that a quote followed by a combining mark is still a quote.
struct FormulaLexer {
  /// A text that is not closed is the last token, with what it holds so far.
  private(set) var tokens = [FormulaToken]()
  private(set) var comments = [Range<Int>]()
  private(set) var issue: FormulaIssue?

  private let source: String
  private let scalars: [Unicode.Scalar]
  private var index = 0
  private var offset = 0

  private static let words: [String: FormulaSymbol] = ["and": .and, "or": .or, "not": .not]
  private static let pairs: [String: FormulaSymbol] = ["==": .equal, "!=": .notEqual, ">=": .greaterOrEqual, "<=": .lessOrEqual, "&&": .and, "||": .or]
  private static let signs: [Unicode.Scalar: FormulaSymbol] = [
    "+": .plus, "-": .minus, "\u{2212}": .minus, "*": .times, "\u{D7}": .times, "/": .divide, "\u{F7}": .divide, "%": .percent, "^": .power, "\u{2260}": .notEqual,
    ">": .greater, "\u{2265}": .greaterOrEqual, "<": .less, "\u{2264}": .lessOrEqual, "!": .not, "?": .question, ":": .colon, ",": .comma, ".": .dot, "(": .open,
    ")": .close, "[": .openList, "]": .closeList,
  ]
  private static let quotes: Set<Unicode.Scalar> = ["\"", "\u{201C}", "\u{201D}"]

  init(_ source: String) {
    self.source = source
    let length = source.utf16.count
    guard length <= FormulaLimits.length else {
      scalars = []
      issue = FormulaIssue(.tooLong, FormulaLimits.length..<length, in: source)
      return
    }
    scalars = Array(source.unicodeScalars)
    while issue == nil, index < scalars.count { next() }
  }

  private mutating func next() {
    let scalar = scalars[index]
    let start = offset
    if scalar.properties.isWhitespace {
      advance()
    } else if scalar == "/", peek(1) == "*" {
      comment()
    } else if Self.quotes.contains(scalar) {
      text(opening: scalar)
    } else if isDigit(scalar) || (scalar == "." && peek(1).map(isDigit) == true && !followsValue) {
      number()
    } else if scalar.properties.isAlphabetic || scalar == "_" {
      name()
    } else if let second = peek(1), let symbol = Self.pairs["\(scalar)\(second)"] {
      advance(2)
      add(.symbol(symbol), from: start)
    } else if let symbol = Self.signs[scalar] {
      advance()
      add(.symbol(symbol), from: start)
    } else {
      advance()
      issue = FormulaIssue(.unexpectedCharacter, start..<offset, in: source)
    }
  }

  private var followsValue: Bool {
    guard let last = tokens.last, last.range.upperBound == offset else { return false }
    return last.symbol == nil || last.symbol == .close || last.symbol == .closeList
  }

  private func peek(_ distance: Int) -> Unicode.Scalar? { index + distance < scalars.count ? scalars[index + distance] : nil }

  private func isDigit(_ scalar: Unicode.Scalar) -> Bool { ("0"..."9").contains(scalar) }

  private mutating func advance(_ count: Int = 1) {
    for scalar in scalars[index..<min(index + count, scalars.count)] { offset += UTF16.width(scalar) }
    index = min(index + count, scalars.count)
  }

  private mutating func add(_ content: FormulaToken.Content, from start: Int) { tokens.append(FormulaToken(content: content, range: start..<offset)) }

  private mutating func comment() {
    let start = offset
    advance(2)
    while index < scalars.count, !(scalars[index] == "*" && peek(1) == "/") { advance() }
    if index == scalars.count { issue = FormulaIssue(.openComment, start..<offset, in: source) }
    advance(2)
    comments.append(start..<offset)
  }

  private mutating func name() {
    let (start, first) = (offset, index)
    while index < scalars.count, isInName(scalars[index]) { advance() }
    var view = String.UnicodeScalarView()
    view.append(contentsOf: scalars[first..<index])
    let name = String(view)
    add(Self.words[name.lowercased()].map { .symbol($0) } ?? .name(name), from: start)
  }

  private func isInName(_ scalar: Unicode.Scalar) -> Bool {
    if scalar == "_" || scalar.properties.isAlphabetic || scalar.properties.numericType != nil { return true }
    switch scalar.properties.generalCategory {
    case .nonspacingMark, .spacingMark, .enclosingMark: return true
    default: return false
    }
  }

  private mutating func number() {
    let (start, first) = (offset, index)
    digits()
    if peek(0) == ".", let next = peek(1), isDigit(next) {
      advance()
      digits()
    }
    if let mark = peek(0), mark == "e" || mark == "E" {
      let hasSign = peek(1) == "+" || peek(1) == "-"
      if let next = peek(hasSign ? 2 : 1), isDigit(next) {
        advance(hasSign ? 2 : 1)
        digits()
      }
    }
    let text = String(String.UnicodeScalarView(scalars[first..<index]))
    guard let number = DecimalText.number(text), FormulaNumber.isExact(text), FormulaNumber.isInRange(number) else {
      issue = FormulaIssue(.invalidNumber, start..<offset, in: source)
      return
    }
    add(.number(number), from: start)
  }

  private mutating func digits() { while let scalar = peek(0), isDigit(scalar) { advance() } }

  /// A straight quote closes with a straight one and a curly quote with either curly one, so that a formula pasted from a text with typographic quotes still reads.
  private mutating func text(opening: Unicode.Scalar) {
    let start = offset
    var view = String.UnicodeScalarView()
    advance()
    while let scalar = peek(0) {
      if scalar == opening || (opening != "\"" && scalar != "\"" && Self.quotes.contains(scalar)) {
        advance()
        add(.text(String(view)), from: start)
        return
      }
      guard scalar == "\\" else {
        view.append(scalar)
        advance()
        continue
      }
      guard let escaped = peek(1) else { break }
      switch escaped {
      case "n": view.append("\n")
      case "t": view.append("\t")
      case "\\": view.append("\\")
      case _ where Self.quotes.contains(escaped): view.append(escaped)
      default:
        let width = UTF16.width(scalar) + UTF16.width(escaped)
        issue = FormulaIssue(.unknownEscape, offset..<offset + width, in: source)
        return
      }
      advance(2)
    }
    advance(scalars.count - index)
    add(.text(String(view)), from: start)
    issue = FormulaIssue(.openText, start..<offset, in: source)
  }

  /// A text as a literal that reads back as the same text.
  static func quoted(_ text: String) -> String {
    var result = "\""
    for scalar in text.unicodeScalars {
      switch scalar {
      case "\"": result += "\\\""
      case "\\": result += "\\\\"
      case "\n": result += "\\n"
      case "\t": result += "\\t"
      default: result.unicodeScalars.append(scalar)
      }
    }
    return result + "\""
  }
}
