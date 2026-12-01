import Foundation
import ShadowAI
import ShadowTestSupport
import Testing

@testable import Memoir

@Suite("Ask spend card", TestTimeLimit.quick)
struct AskSpendCardTests {
  private static let estimate = Cost(nanoUSD: 130_000_000)

  @Test("should show no line while no call waits for its price")
  func shouldShowNoLineWithoutPendingCalls() {
    #expect(AskSpendCard.pendingLine(SpendSummary(today: .zero, month: .zero, pendingCalls: 0)) == nil)
  }

  @Test("should name how many calls wait for their price and the estimate they count at", arguments: [(1, "1 call"), (3, "3 calls")])
  func shouldNameTheEstimate(pending: Int, words: String) throws {
    let summary = SpendSummary(
      today: .zero, month: Cost(nanoUSD: 1_000_000_000), pendingCalls: pending, pendingToday: pending, pendingCallEstimate: Self.estimate, estimateBasis: .thisMonth)

    let line = try #require(AskSpendCard.pendingLine(summary))

    #expect(line.hasPrefix(words))
    #expect(line.contains(AskCopy.money(Self.estimate)))
  }

  @Test("should say pending calls are not counted when nothing has a price to estimate them from")
  func shouldSayPendingCallsAreNotCountedWithoutAPrice() throws {
    let summary = SpendSummary(today: .zero, month: .zero, pendingCalls: 2, pendingToday: 2)

    let line = try #require(AskSpendCard.pendingLine(summary))

    #expect(line.hasPrefix("2 calls"))
    #expect(!line.contains(AskCopy.money(.zero)))
  }

  @Test("should agree with the cap: a total shown at the limit is the one the decision reached")
  func shouldAgreeWithTheCap() {
    let summary = SpendSummary(
      today: Cost(nanoUSD: 500_000_000), month: Cost(nanoUSD: 500_000_000), pendingCalls: 4, pendingToday: 4, pendingCallEstimate: Self.estimate,
      estimateBasis: .thisMonth)
    let limits = SpendLimits(daily: Cost(nanoUSD: 1_000_000_000))

    #expect(Spend.decision(for: summary, limits: limits) == .dailyLimitReached(spent: summary.estimatedToday, limit: limits.daily ?? .zero))
    #expect(summary.estimatedToday == Cost(nanoUSD: 1_020_000_000))
  }
}
