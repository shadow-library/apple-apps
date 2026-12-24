import Foundation

/// Decimal arithmetic that never traps, never gives a value that is no number and rounds the same way everywhere. Sums, differences and products are exact as long
/// as they fit in 38 digits; quotients and roots are rounded to 20 digits after the point, or to 20 digits in all when they are smaller than one.
enum FormulaNumber {
  /// Foundation's own arithmetic traps when an exponent leaves its range, so numbers stay far from it: any two of them can be multiplied and divided.
  static let limit = Decimal(sign: .plus, exponent: 40, significand: 1)
  static let places = 36
  private static let quotientDigits = 20
  private static let textDigits = 15
  private static let digits = 38
  private static let wholeLimit = Decimal(sign: .plus, exponent: 15, significand: 1)

  /// The steps that count for what takes much longer than a sum.
  enum Effort {
    static let division = 4
    static let root = 8
    static let power = 16
  }

  static func isInRange(_ number: Decimal) -> Bool { number.isFinite && number.magnitude < limit }

  /// Whether a literal has no more digits than are kept.
  static func isExact(_ literal: String) -> Bool {
    literal.prefix { $0 != "e" && $0 != "E" }.filter { $0 != "." }.drop { $0 == "0" }.count <= digits
  }

  static func bounded(_ number: Decimal) throws(FormulaFailure) -> Decimal {
    guard isInRange(number) else { throw FormulaFailure(.numberTooLarge) }
    return number.exponent < -places ? rounded(number, to: places) : number
  }

  static func sum(_ first: Decimal, _ second: Decimal) throws(FormulaFailure) -> Decimal { try bounded(first + second) }
  static func difference(_ first: Decimal, _ second: Decimal) throws(FormulaFailure) -> Decimal { try bounded(first - second) }
  static func product(_ first: Decimal, _ second: Decimal) throws(FormulaFailure) -> Decimal { try bounded(first * second) }

  static func quotient(_ first: Decimal, _ second: Decimal) throws(FormulaFailure) -> Decimal {
    guard !second.isZero else { throw FormulaFailure(.divisionByZero) }
    return settled(try bounded(first / second), digits: quotientDigits)
  }

  /// What is left of a division whose quotient is rounded down, so it has the sign of the divisor: -7 % 3 is 2.
  static func remainder(_ first: Decimal, _ second: Decimal) throws(FormulaFailure) -> Decimal {
    guard !second.isZero else { throw FormulaFailure(.divisionByZero) }
    var times = floor(try bounded(first / second))
    guard isWhole(times), digitCount(times) + digitCount(second) <= digits else { throw FormulaFailure(.numberTooLarge) }
    var rest = first - times * second
    if !rest.isZero, (rest < 0) != (second < 0) {
      times -= 1
      rest = first - times * second
    } else if rest.magnitude >= second.magnitude {
      times += 1
      rest = first - times * second
    }
    return try bounded(rest)
  }

  static func power(_ base: Decimal, _ exponent: Decimal) throws(FormulaFailure) -> Decimal {
    if exponent.isZero { return 1 }
    if base.isZero {
      guard exponent > 0 else { throw FormulaFailure(.divisionByZero) }
      return 0
    }
    if base == 1 { return 1 }
    if isWhole(exponent) { return try wholePower(base, exponent) }
    guard base > 0 else { throw FormulaFailure(.noRealResult) }
    if isWhole(exponent * 2) { return try wholePower(try root(base), exponent * 2) }
    let result = pow(NSDecimalNumber(decimal: base).doubleValue, NSDecimalNumber(decimal: exponent).doubleValue)
    guard result.isFinite, result < 1e40 else { throw FormulaFailure(.numberTooLarge) }
    guard result > 1e-36, let number = DecimalText.number("\(result)") else { return 0 }
    return significant(number, digits: textDigits)
  }

  private static func wholePower(_ base: Decimal, _ exponent: Decimal) throws(FormulaFailure) -> Decimal {
    guard exponent.magnitude < wholeLimit else { throw FormulaFailure(.numberTooLarge) }
    let isInverse = exponent < 0
    var left = NSDecimalNumber(decimal: exponent.magnitude).int64Value
    var factor = isInverse && base.magnitude < 1 ? try bounded(1 / base) : base
    var result = Decimal(1)
    while left > 0 {
      if left & 1 == 1 {
        result = result * factor
        guard result.magnitude < limit else {
          if isInverse, base.magnitude >= 1 { return 0 }
          throw FormulaFailure(.numberTooLarge)
        }
        result = rounded(result, to: places)
      }
      left >>= 1
      guard left > 0 else { break }
      factor = factor * factor
      guard factor.magnitude < limit else {
        if isInverse, base.magnitude >= 1 { return 0 }
        throw FormulaFailure(.numberTooLarge)
      }
      factor = rounded(factor, to: places)
      if factor.isZero { return 0 }
    }
    guard isInverse else { return result }
    return settled(base.magnitude < 1 ? result : try bounded(1 / result), digits: quotientDigits)
  }

  static func root(_ number: Decimal) throws(FormulaFailure) -> Decimal {
    guard number >= 0 else { throw FormulaFailure(.noRealResult) }
    guard !number.isZero else { return 0 }
    guard var root = DecimalText.number("\(NSDecimalNumber(decimal: number).doubleValue.squareRoot())"), !root.isZero else { return 0 }
    for _ in 0..<4 { root = (root + number / root) / 2 }
    return settled(significant(root, digits: digits - 4), digits: quotientDigits)
  }

  /// Half away from zero; negative places round to tens and hundreds.
  static func rounded(_ number: Decimal, to places: Int) -> Decimal {
    var number = number
    var result = Decimal()
    NSDecimalRound(&result, &number, places, .plain)
    return result
  }

  static func floor(_ number: Decimal) -> Decimal {
    let near = rounded(number, to: 0)
    return near > number ? near - 1 : near
  }

  static func ceiling(_ number: Decimal) -> Decimal {
    let near = rounded(number, to: 0)
    return near < number ? near + 1 : near
  }

  static func isWhole(_ number: Decimal) -> Bool { number.exponent >= 0 || rounded(number, to: 0) == number }

  /// Nil for a fraction and for a number no count, index or number of days can be.
  static func whole(_ number: Decimal) -> Int? {
    guard number.isFinite, number.magnitude < wholeLimit, isWhole(number) else { return nil }
    return NSDecimalNumber(decimal: number).intValue
  }

  /// The number as text. Fifteen digits after the point show every number the owner types and hide what rounding left: a third times three reads as 1.
  static func text(_ number: Decimal) -> String { DecimalText.string(settled(number, digits: textDigits)) }

  /// Digits after the point for a number of one or more, digits in all for a smaller one.
  private static func settled(_ number: Decimal, digits: Int) -> Decimal {
    guard number.exponent < -digits else { return number }
    return rounded(number, to: digits - min(digitCount(number) + number.exponent, 0))
  }

  private static func significant(_ number: Decimal, digits: Int) -> Decimal {
    let count = digitCount(number)
    return count <= digits ? number : rounded(number, to: digits - count - number.exponent)
  }

  private static func digitCount(_ number: Decimal) -> Int { DecimalText.string(number.significand).count }
}
