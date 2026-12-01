extension Double {
  // Intl en-US toLocaleString: the shortest decimal rounded half away from zero to three fraction digits, comma-grouped; "∞", "NaN" and "-0" as Intl writes them.
  public var enUSGrouped: String {
    if isNaN { return "NaN" }
    let sign = self.sign == .minus ? "-" : ""
    if isInfinite { return sign + "∞" }
    let (integer, fraction) = Self.roundedDigits(of: abs(self).jsString)
    return sign + Self.grouped(integer) + (fraction.isEmpty ? "" : "." + fraction)
  }

  private static let fractionPlaces = 3

  private static func roundedDigits(of shortest: String) -> (integer: String, fraction: String) {
    let parts = shortest.split(separator: "e", omittingEmptySubsequences: false)
    let exponent = parts.count > 1 ? Int(parts[1]) ?? 0 : 0
    let mantissa = parts[0].split(separator: ".", omittingEmptySubsequences: false)
    var digits = Array((mantissa[0] + (mantissa.count > 1 ? mantissa[1] : "")).utf8).map { Int($0) - 0x30 }
    let point = mantissa[0].count + exponent
    if point <= 0 {
      digits.insert(contentsOf: repeatElement(0, count: -point), at: 0)
    } else if point > digits.count {
      digits.append(contentsOf: repeatElement(0, count: point - digits.count))
    }
    var integerCount = max(point, 0)
    if integerCount == 0 {
      digits.insert(0, at: 0)
      integerCount = 1
    }
    let keep = integerCount + fractionPlaces
    if digits.count > keep {
      let roundsUp = digits[keep] >= 5
      digits.removeSubrange(keep...)
      if roundsUp {
        var index = digits.count - 1
        while index >= 0, digits[index] == 9 {
          digits[index] = 0
          index -= 1
        }
        if index >= 0 {
          digits[index] += 1
        } else {
          digits.insert(1, at: 0)
          integerCount += 1
        }
      }
    }
    var integer = digits[..<integerCount].drop { $0 == 0 }.map(String.init).joined()
    if integer.isEmpty { integer = "0" }
    var fraction = digits[integerCount...].map(String.init).joined()
    while fraction.last == "0" { fraction.removeLast() }
    return (integer, fraction)
  }

  private static func grouped(_ digits: String) -> String {
    var grouped = ""
    for (offset, digit) in digits.enumerated() {
      if offset > 0, (digits.count - offset) % 3 == 0 { grouped += "," }
      grouped.append(digit)
    }
    return grouped
  }
}
