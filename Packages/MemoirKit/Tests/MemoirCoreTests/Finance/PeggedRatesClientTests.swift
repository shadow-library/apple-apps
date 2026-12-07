import Foundation
import ShadowCore
import ShadowStore
import ShadowTestSupport
import Testing

@testable import MemoirCore

@Suite("Pegged rates client", TestTimeLimit.quick)
struct PeggedRatesClientTests {
  private static let usd = MoneyReadsFixture.currency("USD")
  private static let eur = MoneyReadsFixture.currency("EUR")
  private static let nok = MoneyReadsFixture.currency("NOK")
  private static let inr = MoneyReadsFixture.currency("INR")
  private static let aed = MoneyReadsFixture.currency("AED")
  private static let omr = MoneyReadsFixture.currency("OMR")
  private static let bhd = MoneyReadsFixture.currency("BHD")
  private static let kwd = MoneyReadsFixture.currency("KWD")
  private static let day = MoneyReadsFixture.date("2026-11-10")

  private static func pair(_ base: CurrencyCode, _ quote: CurrencyCode) -> CurrencyPair {
    CurrencyPair(base: base, quote: quote)
  }

  @Test func shouldAskAPeggedCurrencyThroughTheDollarAndScaleItByThePeg() async throws {
    let wrapped = ScriptedRatesClient([Self.day: [Self.pair(Self.usd, Self.inr): MoneyReadsFixture.decimal("84.1234")]])
    let rates = try await PeggedRatesClient(wrapped).rates(for: [Self.pair(Self.aed, Self.inr)], on: Self.day)

    #expect(rates == [Self.pair(Self.aed, Self.inr): MoneyReadsFixture.decimal("22.906303607896528251")])
    #expect(wrapped.requests.map(\.pairs) == [[Self.pair(Self.usd, Self.inr)]])
  }

  @Test func shouldScaleIntoAPeggedQuote() async throws {
    let wrapped = ScriptedRatesClient([Self.day: [Self.pair(Self.inr, Self.usd): MoneyReadsFixture.decimal("0.0118877")]])
    let rates = try await PeggedRatesClient(wrapped).rates(for: [Self.pair(Self.inr, Self.aed)], on: Self.day)

    #expect(rates == [Self.pair(Self.inr, Self.aed): MoneyReadsFixture.decimal("0.04365757825")])
  }

  @Test func shouldWorkOutAPairOfTwoPegsWithoutAsking() async throws {
    let wrapped = ScriptedRatesClient([:])
    let rates = try await PeggedRatesClient(wrapped).rates(for: [Self.pair(Self.bhd, Self.aed), Self.pair(Self.aed, Self.usd)], on: Self.day)

    #expect(
      rates == [
        Self.pair(Self.bhd, Self.aed): MoneyReadsFixture.decimal("9.767287234042553191"),
        Self.pair(Self.aed, Self.usd): MoneyReadsFixture.decimal("0.272294077603812117"),
      ])
    #expect(wrapped.requests.isEmpty)
  }

  @Test func shouldAskOneDollarPairForEveryPegThatNeedsIt() async throws {
    let wrapped = ScriptedRatesClient([Self.day: [Self.pair(Self.usd, Self.inr): MoneyReadsFixture.decimal("84")]])
    let rates = try await PeggedRatesClient(wrapped).rates(
      for: [Self.pair(Self.aed, Self.inr), Self.pair(Self.omr, Self.inr), Self.pair(Self.usd, Self.inr)], on: Self.day)

    #expect(rates.count == 3)
    #expect(rates[Self.pair(Self.usd, Self.inr)] == MoneyReadsFixture.decimal("84"))
    #expect(wrapped.requests.map(\.pairs) == [[Self.pair(Self.usd, Self.inr)]])
  }

  @Test func shouldPassAnUnpeggedPairThroughUntouched() async throws {
    let wrapped = ScriptedRatesClient([Self.day: [Self.pair(Self.nok, Self.eur): MoneyReadsFixture.decimal("0.093301")]])
    let rates = try await PeggedRatesClient(wrapped).rates(for: [Self.pair(Self.nok, Self.eur)], on: Self.day)

    #expect(rates == [Self.pair(Self.nok, Self.eur): MoneyReadsFixture.decimal("0.093301")])
  }

  @Test func shouldLeaveOutAPegWhoseDollarRateIsMissing() async throws {
    let wrapped = ScriptedRatesClient([:])
    let rates = try await PeggedRatesClient(wrapped).rates(for: [Self.pair(Self.aed, Self.inr), Self.pair(Self.kwd, Self.inr)], on: Self.day)

    #expect(rates.isEmpty)
    #expect(wrapped.requests.map(\.pairs) == [[Self.pair(Self.usd, Self.inr), Self.pair(Self.kwd, Self.inr)]], "the dinar follows a basket, so it is asked as it is")
  }

  @Test func shouldLetAnAEDExpenseConvertIntoAnINRHome() async throws {
    let store = try MemoirStore.openInMemory(.main)
    try await store.write { transaction in
      try FinanceFixture.settings(home: Self.inr).create(in: &transaction)
      try FinanceFixture.expense(1, amountMinor: 10_000, currency: Self.aed, on: Self.day).create(in: &transaction)
    }
    let wrapped = ScriptedRatesClient([Self.day: [Self.pair(Self.usd, Self.inr): MoneyReadsFixture.decimal("84.1234")]])
    let report = try await RateFiller(client: PeggedRatesClient(wrapped)).fill(store, today: FinanceFixture.today)

    #expect(report.recordedRates == 1)
    let ledger = try await FinanceFixture.ledger(in: store)
    let converter = try #require(ledger.converter)
    #expect(ledger.expenses.map { converter.homeAmount(of: $0) } == [.converted(229_063)])
  }
}
