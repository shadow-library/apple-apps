extension ListRank {
  static let digits: [UInt8] = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz".utf8)

  /// The shortest rank strictly between `lower` and `upper`, a missing bound being open: below every rank, above every rank, or the middle digit with
  /// neither. Nil when `lower` is not below `upper`, or the rank would be longer than `maximumLength`, which never happens while both are shorter than it.
  public static func between(_ lower: ListRank?, _ upper: ListRank?) -> ListRank? {
    if let lower, let upper, !(lower < upper) { return nil }
    let middle = midpoint(Array((lower?.text ?? "").utf8)[...], upper.map { Array($0.text.utf8)[...] })
    return ListRank(String(decoding: middle, as: UTF8.self))
  }

  /// `count` ranks spread evenly over the fewest digits that hold them (one digit up to 61, two up to 3,843), in order; nil past two digits.
  static func spread(_ count: Int) -> [ListRank]? {
    let base = digits.count
    guard count >= 0, count < base * base else { return nil }
    let length = count < base ? 1 : 2
    let span = length == 1 ? base : base * base
    return (0..<count).compactMap { index in
      let value = (index + 1) * span / (count + 1)
      var text = length == 1 ? [digits[value]] : [digits[value / base], digits[value % base]]
      while text.count > 1, text.last == digits[0] { text.removeLast() }
      return ListRank(String(decoding: text, as: UTF8.self))
    }
  }

  /// A digit missing from `lower` reads as the lowest digit and one missing from `upper` as one past the highest, so the result never ends in the lowest
  /// digit and always sorts strictly between.
  private static func midpoint(_ lower: ArraySlice<UInt8>, _ upper: ArraySlice<UInt8>?) -> [UInt8] {
    if let upper {
      var shared = 0
      while shared < upper.count, (lower.dropFirst(shared).first ?? digits[0]) == upper[upper.startIndex + shared] { shared += 1 }
      if shared > 0 { return Array(upper.prefix(shared)) + midpoint(lower.dropFirst(shared), upper.dropFirst(shared)) }
    }
    let low = lower.first.map(value(of:)) ?? 0
    let high = upper?.first.map(value(of:)) ?? digits.count
    if high - low > 1 { return [digits[(low + high + 1) / 2]] }
    if let upper, upper.count > 1 { return [upper[upper.startIndex]] }
    return [digits[low]] + midpoint(lower.dropFirst(), nil)
  }

  private static func value(of digit: UInt8) -> Int {
    digits.firstIndex(of: digit) ?? 0
  }
}
