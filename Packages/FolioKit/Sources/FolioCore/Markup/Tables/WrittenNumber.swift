import Foundation

/// A number as people and programs write it: `1,234.50`, `1.234,50`, `-5`, `(5)`, `12%`, `$3`, `3 €`, `1.5e-3`. Whether the point or the comma in `1,234` is the
/// decimal sign cannot be told from one text, so that is asked for when the value is taken.
struct WrittenNumber {
  enum DecimalSign: CaseIterable {
    case point
    case comma
  }

  let isPercent: Bool
  /// An ISO code, when a currency is named.
  let currency: String?
  private let hasExponent: Bool
  private let point: Reading?
  private let comma: Reading?

  private struct Reading {
    var value: Decimal
    var decimals: Int
    var hasGroups: Bool
  }

  private static let percent: Unicode.Scalar = "%"

  init?(_ text: String) {
    guard text.utf8.count <= 64, text.utf8.contains(where: MarkupByte.isDigit) else { return nil }
    var rest = Array(text.unicodeScalars)[...]
    func trim() {
      while let first = rest.first, first.properties.isWhitespace { rest.removeFirst() }
      while let last = rest.last, last.properties.isWhitespace { rest.removeLast() }
    }
    trim()
    var isNegative = false
    // Bookkeepers write a loss in parentheses.
    if rest.first == "(", rest.last == ")" {
      rest = rest.dropFirst().dropLast()
      isNegative = true
    }
    var hasSign = isNegative
    func takeSign() {
      guard !hasSign, let first = rest.first, first == "-" || first == "\u{2212}" || first == "+" else { return }
      isNegative = first != "+"
      hasSign = true
      rest.removeFirst()
    }
    trim()
    takeSign()
    trim()
    var currency: String?
    if let first = rest.first, !Self.isDigit(first), let (code, count) = Self.currency(at: rest, isAtEnd: false) {
      currency = code
      rest = rest.dropFirst(count)
      trim()
      takeSign()
    }
    var isPercent = false
    if rest.last == Self.percent {
      guard currency == nil else { return nil }
      isPercent = true
      rest.removeLast()
      trim()
    } else if currency == nil, let last = rest.last, !Self.isDigit(last), let (code, count) = Self.currency(at: rest, isAtEnd: true) {
      currency = code
      rest = rest.dropLast(count)
      trim()
    }
    var exponent = 0
    if currency == nil, let sign = rest.firstIndex(where: { $0 == "e" || $0 == "E" }) {
      let digits = rest[(sign + 1)...].drop { $0 == "+" || $0 == "-" }
      guard rest.endIndex - sign - 1 - digits.count <= 1, (1...2).contains(digits.count), digits.allSatisfy(Self.isDigit),
        let value = Int(String(String.UnicodeScalarView(rest[(sign + 1)...])))
      else { return nil }
      exponent = value
      rest = rest[..<sign]
    }
    var digits = [UInt8]()
    for scalar in rest {
      switch scalar {
      case "0"..."9", ".", ",", "'": digits.append(UInt8(truncatingIfNeeded: scalar.value))
      case "\u{2019}": digits.append(UInt8(ascii: "'"))
      case " ", "\u{A0}", "\u{202F}", "\u{2009}": digits.append(MarkupByte.space)
      default: return nil
      }
    }
    point = Self.reading(digits, UInt8(ascii: "."), exponent - (isPercent ? 2 : 0), isNegative)
    comma = Self.reading(digits, UInt8(ascii: ","), exponent - (isPercent ? 2 : 0), isNegative)
    guard point != nil || comma != nil else { return nil }
    self.isPercent = isPercent
    self.currency = currency
    // An exponent says nothing about how the others are written.
    hasExponent = exponent != 0
  }

  /// Nil when the text is no number read this way.
  func value(_ sign: DecimalSign) -> Decimal? { reading(sign)?.value }

  /// How many digits stand after the decimal sign.
  func decimals(_ sign: DecimalSign) -> Int { hasExponent ? 0 : reading(sign)?.decimals ?? 0 }

  func hasGroups(_ sign: DecimalSign) -> Bool { reading(sign)?.hasGroups ?? false }

  private func reading(_ sign: DecimalSign) -> Reading? { sign == .point ? point : comma }

  private static func isDigit(_ scalar: Unicode.Scalar) -> Bool { scalar >= "0" && scalar <= "9" }

  private static func reading(_ digits: [UInt8], _ mark: UInt8, _ exponent: Int, _ isNegative: Bool) -> Reading? {
    let split = digits.firstIndex(of: mark) ?? digits.count
    let fraction = digits.dropFirst(split + 1)
    guard fraction.allSatisfy(MarkupByte.isDigit), split == digits.count || !fraction.isEmpty else { return nil }
    let groups = digits[..<split].split(omittingEmptySubsequences: false) { !MarkupByte.isDigit($0) }
    let whole = Array(groups.joined())
    if groups.count > 1 {
      let separators = Set(digits[..<split].filter { !MarkupByte.isDigit($0) })
      // Groups are of three, or of two before the last three as in India.
      guard separators.count == 1, groups[0].count >= 1, groups[0].count <= 3, groups.last?.count == 3,
        groups.dropFirst().allSatisfy({ $0.count == 3 })
          || (groups[0].count <= 2 && separators.contains(UInt8(ascii: ",")) && groups.dropFirst().dropLast().allSatisfy { $0.count == 2 })
      else { return nil }
    }
    // Digits that begin with a zero or are very many are a code or a card number, and would not come back from a number as they were.
    guard whole.count <= 15, whole.count < 2 || whole.first != UInt8(ascii: "0"), !whole.isEmpty || !fraction.isEmpty, whole.count + fraction.count <= 34 else { return nil }
    guard let number = decimal(whole + fraction) else { return nil }
    let value = Decimal(sign: isNegative && number != 0 ? .minus : .plus, exponent: exponent - fraction.count, significand: number)
    return value.isFinite ? Reading(value: value, decimals: fraction.count, hasGroups: groups.count > 1) : nil
  }

  private static func decimal(_ digits: [UInt8]) -> Decimal? {
    guard digits.count > 18 else { return Decimal(digits.reduce(0) { $0 * 10 + Int64($1 - UInt8(ascii: "0")) }) }
    return DecimalText.number(String(decoding: digits, as: UTF8.self))
  }

  private static let signs: [(sign: String, code: String)] = [
    ("US$", "USD"), ("CA$", "CAD"), ("NZ$", "NZD"), ("HK$", "HKD"), ("R$", "BRL"), ("A$", "AUD"), ("C$", "CAD"), ("S$", "SGD"), ("$", "USD"), ("\u{20AC}", "EUR"),
    ("\u{A3}", "GBP"), ("\u{A5}", "JPY"), ("\u{20B9}", "INR"), ("\u{20A9}", "KRW"), ("\u{20BD}", "RUB"), ("\u{20BA}", "TRY"), ("\u{20B4}", "UAH"),
    ("\u{E3F}", "THB"), ("\u{20AB}", "VND"), ("\u{20AA}", "ILS"), ("\u{20B1}", "PHP"), ("z\u{142}", "PLN"), ("K\u{10D}", "CZK"),
  ]
  private static let codes: Set<String> = [
    "AED", "ARS", "AUD", "BGN", "BRL", "CAD", "CHF", "CLP", "CNY", "COP", "CZK", "DKK", "EGP", "EUR", "GBP", "HKD", "HUF", "IDR", "ILS", "INR", "ISK", "JPY", "KES", "KRW", "MAD",
    "MXN", "MYR", "NGN", "NOK", "NZD", "PEN", "PHP", "PKR", "PLN", "QAR", "RON", "RSD", "RUB", "SAR", "SEK", "SGD", "THB", "TRY", "TWD", "UAH", "USD", "VND", "ZAR",
  ]

  /// The currency named at one end, and how many characters name it.
  private static func currency(at text: ArraySlice<Unicode.Scalar>, isAtEnd: Bool) -> (code: String, count: Int)? {
    for entry in signs {
      let count = entry.sign.unicodeScalars.count
      if (isAtEnd ? text.suffix(count) : text.prefix(count)).elementsEqual(entry.sign.unicodeScalars) { return (entry.code, count) }
    }
    let word = String(String.UnicodeScalarView(isAtEnd ? text.suffix(3) : text.prefix(3)))
    return codes.contains(word) ? (word, 3) : nil
  }
}
