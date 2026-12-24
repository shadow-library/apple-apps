import ShadowCore

/// A place in a list the owner orders, compared by its bytes. The first character says how many digits its whole part has, so adding at either end counts up or
/// down and stays short, and only an insert between two neighbours adds a fraction digit. Moving an item rewrites only that item's rank, so two devices
/// reordering one list keep both moves; items that end up with one rank are ordered by id.
public struct Rank: Hashable, Comparable, Sendable, CustomStringConvertible {
  public static let maximumLength = 200
  public static let first = Rank(validated: Array("a0".utf8))

  static let digits: [UInt8] = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz".utf8)
  private static let zero = digits[0]

  public let text: String

  public init?(_ text: String) {
    let bytes = Array(text.utf8)
    guard bytes.count <= Self.maximumLength, let length = Self.wholeLength(bytes.first), bytes.count >= length, bytes.allSatisfy(Self.isDigit),
      bytes.count == length || bytes.last != Self.zero, bytes != Self.smallestWhole
    else { return nil }
    self.text = text
  }

  private init(validated bytes: [UInt8]) {
    text = String(decoding: bytes, as: UTF8.self)
  }

  public var description: String { text }

  public static func < (lhs: Rank, rhs: Rank) -> Bool { lhs.text.utf8.lexicographicallyPrecedes(rhs.text.utf8) }

  /// A rank strictly between two, a missing bound being open. Nil when `lower` is not below `upper` or no rank of an allowed length fits.
  public static func between(_ lower: Rank?, _ upper: Rank?) -> Rank? {
    if let lower, let upper, !(lower < upper) { return nil }
    let bytes: [UInt8]?
    switch (lower.map { Array($0.text.utf8) }, upper.map { Array($0.text.utf8) }) {
    case (nil, nil): return first
    case (let lower?, nil): bytes = after(lower)
    case (nil, let upper?): bytes = before(upper)
    case (let lower?, let upper?):
      let (low, high) = (whole(of: lower), whole(of: upper))
      if low == high {
        bytes = low + midpoint(Array(lower.dropFirst(low.count)), Array(upper.dropFirst(high.count)))
      } else if let next = increment(low), next.lexicographicallyPrecedes(upper) {
        bytes = next
      } else {
        bytes = low + midpoint(Array(lower.dropFirst(low.count)), nil)
      }
    }
    guard let bytes, bytes.count <= maximumLength, bytes != smallestWhole else { return nil }
    return Rank(validated: bytes)
  }

  /// `count` ranks in order inside the gap, each as short as the gap allows.
  public static func between(_ lower: Rank?, _ upper: Rank?, count: Int) -> [Rank]? {
    guard count > 0 else { return [] }
    guard upper != nil else {
      var ranks = [Rank]()
      while ranks.count < count {
        guard let next = between(ranks.last ?? lower, nil) else { return nil }
        ranks.append(next)
      }
      return ranks
    }
    guard let middle = between(lower, upper) else { return nil }
    let left = (count - 1) / 2
    guard let before = between(lower, middle, count: left), let after = between(middle, upper, count: count - 1 - left) else { return nil }
    return before + [middle] + after
  }

  private static func after(_ lower: [UInt8]) -> [UInt8]? {
    let low = whole(of: lower)
    return increment(low) ?? low + midpoint(Array(lower.dropFirst(low.count)), nil)
  }

  private static func before(_ upper: [UInt8]) -> [UInt8]? {
    let high = whole(of: upper)
    if high == smallestWhole { return high + midpoint([], Array(upper.dropFirst(high.count))) }
    if upper.count > high.count { return high }
    guard let previous = decrement(high) else { return nil }
    return previous == smallestWhole ? previous + midpoint([], nil) : previous
  }

  private static let smallestWhole: [UInt8] = [UInt8(ascii: "A")] + [UInt8](repeating: zero, count: 26)

  private static func wholeLength(_ head: UInt8?) -> Int? {
    switch head {
    case .some(let head) where (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(head): Int(head - UInt8(ascii: "a")) + 2
    case .some(let head) where (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(head): Int(UInt8(ascii: "Z") - head) + 2
    default: nil
    }
  }

  private static func whole(of bytes: [UInt8]) -> [UInt8] { Array(bytes.prefix(wholeLength(bytes.first) ?? 1)) }

  private static func increment(_ whole: [UInt8]) -> [UInt8]? {
    var next = whole
    for index in stride(from: next.count - 1, to: 0, by: -1) {
      let value = value(of: next[index]) + 1
      guard value == digits.count else {
        next[index] = digits[value]
        return next
      }
      next[index] = zero
    }
    switch whole[0] {
    case UInt8(ascii: "Z"): return Array("a0".utf8)
    case UInt8(ascii: "z"): return nil
    case let head where head >= UInt8(ascii: "a"): return [head + 1] + next.dropFirst() + [zero]
    case let head: return [head + 1] + next.dropFirst(2)
    }
  }

  private static func decrement(_ whole: [UInt8]) -> [UInt8]? {
    let nine = digits[digits.count - 1]
    var next = whole
    for index in stride(from: next.count - 1, to: 0, by: -1) {
      let value = value(of: next[index]) - 1
      guard value < 0 else {
        next[index] = digits[value]
        return next
      }
      next[index] = nine
    }
    switch whole[0] {
    case UInt8(ascii: "a"): return [UInt8(ascii: "Z"), nine]
    case UInt8(ascii: "A"): return nil
    case let head where head > UInt8(ascii: "a"): return [head - 1] + next.dropFirst(2)
    case let head: return [head - 1] + next.dropFirst() + [nine]
    }
  }

  /// The digits strictly between two fractions, neither ending in the lowest digit; a missing `upper` is one past the highest.
  private static func midpoint(_ lower: [UInt8], _ upper: [UInt8]?) -> [UInt8] {
    if let upper {
      var shared = 0
      while shared < upper.count, (shared < lower.count ? lower[shared] : zero) == upper[shared] { shared += 1 }
      if shared > 0 { return Array(upper.prefix(shared)) + midpoint(Array(lower.dropFirst(shared)), Array(upper.dropFirst(shared))) }
    }
    let low = lower.first.map(value(of:)) ?? 0
    let high = upper?.first.map(value(of:)) ?? digits.count
    if high - low > 1 { return [digits[(low + high + 1) / 2]] }
    if let upper, upper.count > 1 { return [upper[0]] }
    return [digits[low]] + midpoint(Array(lower.dropFirst()), nil)
  }

  private static func value(of digit: UInt8) -> Int {
    switch digit {
    case UInt8(ascii: "0")...UInt8(ascii: "9"): Int(digit - UInt8(ascii: "0"))
    case UInt8(ascii: "A")...UInt8(ascii: "Z"): Int(digit - UInt8(ascii: "A")) + 10
    default: Int(digit - UInt8(ascii: "a")) + 36
    }
  }

  private static func isDigit(_ byte: UInt8) -> Bool {
    (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte) || (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte)
      || (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte)
  }
}

extension Rank: StoredValue {
  public init?(stored: JSONValue) {
    guard let text = stored.stringValue else { return nil }
    self.init(text)
  }

  public var stored: JSONValue { .string(text) }
}

/// Ranks for items put into a list whose neighbours may share one rank, which happens when two devices insert at one spot.
public struct RankPlan<ID: Hashable & Sendable>: Sendable {
  public let inserted: [Rank]
  /// The following items that have to move up so that the new ones fit, with their new ranks.
  public let shifted: [(id: ID, rank: Rank)]

  /// Ranks for `count` items at `index` of `siblings`, which are in list order.
  public init(inserting count: Int, at index: Int, in siblings: [(id: ID, rank: Rank)]) {
    let index = min(max(index, 0), siblings.count)
    let lower = index > 0 ? siblings[index - 1].rank : nil
    var end = index
    while end < siblings.count {
      if lower.map({ $0 < siblings[end].rank }) ?? true, let ranks = Rank.between(lower, siblings[end].rank, count: count + end - index) {
        inserted = Array(ranks.prefix(count))
        shifted = zip(siblings[index..<end], ranks.dropFirst(count)).map { ($0.id, $1) }
        return
      }
      end += 1
    }
    let ranks = Rank.between(lower, nil, count: count + siblings.count - index) ?? []
    guard ranks.count == count + siblings.count - index else {
      let all = Rank.between(nil, nil, count: count + siblings.count) ?? []
      inserted = Array(all[index..<(index + count)])
      shifted = zip(siblings.prefix(index), all).map { ($0.id, $1) } + zip(siblings.dropFirst(index), all.dropFirst(index + count)).map { ($0.id, $1) }
      return
    }
    inserted = Array(ranks.prefix(count))
    shifted = zip(siblings.dropFirst(index), ranks.dropFirst(count)).map { ($0.id, $1) }
  }
}
