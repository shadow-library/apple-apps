enum Exact {
  static func floorDivide(_ numerator: Int128, _ denominator: Int128) -> Int128 {
    let quotient = numerator / denominator
    return numerator % denominator != 0 && (numerator < 0) != (denominator < 0) ? quotient - 1 : quotient
  }

  static func roundHalfUp(_ numerator: Int128, _ denominator: Int128) -> Int128 {
    denominator < 0 ? roundHalfUp(-numerator, -denominator) : floorDivide(2 * numerator + denominator, 2 * denominator)
  }
}
