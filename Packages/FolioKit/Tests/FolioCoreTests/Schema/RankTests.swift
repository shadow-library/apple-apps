import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("Rank", TestTimeLimit.property)
struct RankTests {
  @Test func shouldStayShortWhenItemsAreAddedAtOneEnd() throws {
    var last: Rank?
    var first: Rank?
    for _ in 0..<20_000 {
      let next = try #require(Rank.between(last, nil))
      if let last { #expect(last < next) }
      last = next
      let previous = try #require(Rank.between(nil, first))
      if let first { #expect(previous < first) }
      first = previous
    }
    #expect(try #require(last).text.count <= 5)
    #expect(try #require(first).text.count <= 5)
  }

  @Test func shouldFitBetweenAnyTwoNeighbours() throws {
    try forAll { (generator: inout SeededGenerator) in
      var ranks = [Rank.first]
      for _ in 0..<200 {
        let index = Int.random(in: 0...ranks.count, using: &generator)
        let rank = try #require(Rank.between(index > 0 ? ranks[index - 1] : nil, index < ranks.count ? ranks[index] : nil))
        #expect(Rank(rank.text) == rank)
        ranks.insert(rank, at: index)
      }
      #expect(ranks == ranks.sorted())
      #expect(Set(ranks).count == ranks.count)
    }
  }

  @Test func shouldSpreadManyInsideAGap() throws {
    let lower = try #require(Rank("a0"))
    let upper = try #require(Rank("a1"))
    let ranks = try #require(Rank.between(lower, upper, count: 5000))
    #expect(ranks.count == 5000)
    #expect(zip(ranks, ranks.dropFirst()).allSatisfy { $0 < $1 })
    #expect(try #require(ranks.first) > lower && #require(ranks.last) < upper)
    #expect(ranks.allSatisfy { $0.text.count <= 6 })
  }

  @Test(arguments: ["", "a", "a00", "-", "a0é", "b1", "A" + String(repeating: "0", count: 26)])
  func shouldRefuseWhatIsNoRank(_ text: String) { #expect(Rank(text) == nil) }

  @Test func shouldMoveOnlyNeighboursThatShareARank() throws {
    let same = try #require(Rank("a5"))
    let after = try #require(Rank("a6"))
    let plan = RankPlan(inserting: 2, at: 1, in: [(id: 1, rank: same), (id: 2, rank: same), (id: 3, rank: after)])
    #expect(plan.shifted.map(\.id) == [2])
    let order = [same] + plan.inserted + plan.shifted.map(\.rank) + [after]
    #expect(zip(order, order.dropFirst()).allSatisfy { $0 < $1 })
  }
}
