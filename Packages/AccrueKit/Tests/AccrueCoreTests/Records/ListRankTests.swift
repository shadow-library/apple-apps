import Foundation
import ShadowTestSupport
import Testing

@testable import AccrueCore

@Suite("ListRank", TestTimeLimit.property)
struct ListRankTests {
  private static func rank(_ text: String) throws -> ListRank {
    try #require(ListRank(text))
  }

  private static func randomRank(_ generator: inout SeededGenerator, maximumLength: Int) -> ListRank {
    while true {
      let length = generator.int(in: 1...maximumLength)
      var bytes = (0..<length).map { _ in generator.pick(from: ListRank.digits) }
      if generator.chance(0.3) { bytes = Array(repeating: generator.pick(from: [UInt8(ascii: "0"), UInt8(ascii: "z")]), count: length - 1) + [bytes[length - 1]] }
      if let rank = ListRank(String(decoding: bytes, as: UTF8.self)) { return rank }
    }
  }

  @Test func shouldPlaceTheFirstRankInTheMiddleAndRoomAboveAndBelowEveryRank() throws {
    #expect(ListRank.between(nil, nil)?.text == "V")
    #expect(ListRank.between(try Self.rank("V"), nil)?.text == "l")
    #expect(ListRank.between(nil, try Self.rank("V"))?.text == "G")
    #expect(ListRank.between(nil, try Self.rank("1"))?.text == "0V", "below the lowest single digit there is still room")
    #expect(ListRank.between(try Self.rank("z"), nil)?.text == "zV")
    #expect(ListRank.between(try Self.rank("1"), try Self.rank("2"))?.text == "1V")
    #expect(ListRank.between(try Self.rank("1"), try Self.rank("11"))?.text == "10V", "the result never ends in the lowest digit")
  }

  @Test func shouldRefuseBoundsOutOfOrderOrEqual() throws {
    #expect(ListRank.between(try Self.rank("b"), try Self.rank("a")) == nil)
    #expect(ListRank.between(try Self.rank("a"), try Self.rank("a")) == nil)
  }

  @Test func shouldReturnNilRatherThanARankLongerThanTheLimit() throws {
    let longest = try Self.rank(String(repeating: "z", count: ListRank.maximumLength))
    #expect(ListRank.between(longest, nil) == nil)
  }

  @Test func shouldAlwaysFindAValidRankStrictlyBetweenTwoShorterThanTheLimit() throws {
    try forAll(iterations: 2_000) { generator in
      let first = Self.randomRank(&generator, maximumLength: ListRank.maximumLength - 1)
      let second = Self.randomRank(&generator, maximumLength: ListRank.maximumLength - 1)
      guard first != second else { return }
      let (lower, upper) = first < second ? (first, second) : (second, first)
      let middle = try #require(ListRank.between(lower, upper), "room between \(lower) and \(upper)")
      #expect(lower < middle && middle < upper)
      #expect(ListRank(middle.text) == middle, "\(middle) keeps the rank rules")
      #expect(lower.text.utf8.lexicographicallyPrecedes(middle.text.utf8) && middle.text.utf8.lexicographicallyPrecedes(upper.text.utf8), "byte order")
      let below = try #require(ListRank.between(nil, lower))
      let above = try #require(ListRank.between(upper, nil))
      #expect(below < lower && upper < above)
    }
  }

  @Test func shouldKeepFindingRoomWhenInsertingRepeatedlyAtOneSpot() throws {
    var lower = try Self.rank("1")
    let upper = try Self.rank("2")
    for _ in 0..<300 {
      let middle = try #require(ListRank.between(lower, upper))
      #expect(lower < middle && middle < upper)
      lower = middle
    }
    #expect(lower.text.utf8.count <= ListRank.maximumLength)
  }

  @Test func shouldSpreadRanksInOrderOverSingleDigits() throws {
    let spread = try #require(ListRank.spread(3))
    #expect(spread.map(\.text) == ["F", "V", "k"])
    #expect(spread == spread.sorted())
  }

  @Test func shouldSpreadPastSixtyOneRanksOverTwoDigitsInOrder() throws {
    let spread = try #require(ListRank.spread(99))
    #expect(spread.count == 99)
    #expect(spread.allSatisfy { $0.text.utf8.count <= 2 })
    #expect(zip(spread, spread.dropFirst()).allSatisfy { $0 < $1 })
    #expect(ListRank.between(spread.last, nil) != nil)
    #expect(ListRank.spread(ListRank.digits.count * ListRank.digits.count) == nil)
  }
}
