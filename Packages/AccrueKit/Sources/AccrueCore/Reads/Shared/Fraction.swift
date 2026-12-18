public struct Fraction: Sendable, Hashable, Comparable {
  public let numerator: Int
  public let denominator: Int

  /// Reduced, or `nil` when the denominator is zero or the reduced terms do not fit in `Int`.
  static func exactly(_ numerator: Int128, _ denominator: Int128) -> Fraction? {
    guard denominator != 0 else { return nil }
    var (a, b) = (numerator.magnitude, denominator.magnitude)
    while b != 0 { (a, b) = (b, a % b) }
    let divisor = Int128(a == 0 ? 1 : a) * (denominator < 0 ? -1 : 1)
    guard let top = Int(exactly: numerator / divisor), let bottom = Int(exactly: denominator / divisor) else { return nil }
    return Fraction(numerator: top, denominator: bottom)
  }

  public static func < (lhs: Fraction, rhs: Fraction) -> Bool {
    Int128(lhs.numerator) * Int128(rhs.denominator) < Int128(rhs.numerator) * Int128(lhs.denominator)
  }
}
