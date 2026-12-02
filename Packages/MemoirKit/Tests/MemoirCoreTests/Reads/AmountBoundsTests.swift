import Foundation
import Testing

@testable import MemoirCore

@Suite("Amount bounds", TestTimeLimit.quick)
struct AmountBoundsTests {
  private static let english = AmountFormat(decimalSeparator: ".", groupingSeparator: ",")

  private static func bounded(_ text: String, _ currency: String, allowsZero: Bool = false) throws(AmountInputRefusal) -> Int64 {
    try AmountInput.boundedMinorUnits(text, currency: MoneyReadsFixture.currency(currency), format: english, allowsZero: allowsZero)
  }

  private static func rate(_ text: String) throws(RateInputRefusal) -> String {
    try RateInput.rate(text, format: english).text.text
  }

  @Test func shouldScaleTheCeilingByTheCurrencysExponent() throws {
    #expect(try AmountInput.maximumMinorUnits(of: MoneyReadsFixture.currency("JPY")) == 9_999_999_999)
    #expect(try AmountInput.maximumMinorUnits(of: MoneyReadsFixture.currency("EUR")) == 999_999_999_999)
    #expect(try AmountInput.maximumMinorUnits(of: MoneyReadsFixture.currency("KWD")) == 9_999_999_999_999)
    #expect(throws: AmountInputRefusal.unknownCurrency(MoneyReadsFixture.currency("XAU"))) { try AmountInput.maximumMinorUnits(of: MoneyReadsFixture.currency("XAU")) }
  }

  @Test func shouldAcceptTheCeilingAndRefuseOneUnitAboveIt() throws {
    #expect(try Self.bounded("9,999,999,999.99", "EUR") == 999_999_999_999)
    #expect(try Self.bounded("9,999,999,999", "JPY") == 9_999_999_999)
    #expect(try Self.bounded("9,999,999,999.999", "KWD") == 9_999_999_999_999)
    #expect(throws: AmountInputRefusal.aboveMaximum(maximumMinor: 999_999_999_999)) { try Self.bounded("10,000,000,000.00", "EUR") }
    #expect(throws: AmountInputRefusal.aboveMaximum(maximumMinor: 9_999_999_999)) { try Self.bounded("10,000,000,000", "JPY") }
    #expect(throws: AmountInputRefusal.aboveMaximum(maximumMinor: 9_999_999_999_999)) { try Self.bounded("10,000,000,000.000", "KWD") }
  }

  @Test func shouldNameAnAmountPast64BitsByTheCeiling() {
    #expect(throws: AmountInputRefusal.aboveMaximum(maximumMinor: 999_999_999_999)) { try Self.bounded("92233720368547758.08", "EUR") }
    #expect(throws: AmountInputRefusal.aboveMaximum(maximumMinor: 999_999_999_999)) { try Self.bounded("99999999999999", "EUR") }
  }

  @Test func shouldRefuseZeroUnlessItIsAllowedAndAlwaysRefuseANegativeOne() throws {
    #expect(throws: AmountInputRefusal.notAboveZero) { try Self.bounded("0", "EUR") }
    #expect(throws: AmountInputRefusal.notAboveZero) { try Self.bounded("0.00", "EUR") }
    #expect(throws: AmountInputRefusal.notAboveZero) { try Self.bounded("0", "JPY") }
    #expect(try Self.bounded("0", "EUR", allowsZero: true) == 0)
    #expect(try Self.bounded("0.01", "EUR") == 1)
    #expect(throws: AmountInputRefusal.negative) { try Self.bounded("-0.01", "EUR", allowsZero: true) }
    #expect(throws: AmountInputRefusal.empty) { try Self.bounded("", "EUR") }
  }

  @Test func shouldKeepEveryOtherRefusalOfTheUnboundedReader() {
    #expect(throws: AmountInputRefusal.tooPrecise(allowedPlaces: 0)) { try Self.bounded("12.5", "JPY") }
    #expect(throws: AmountInputRefusal.unexpectedCharacter("\u{00A0}")) { try Self.bounded("1\u{00A0}234", "EUR") }
    #expect(throws: AmountInputRefusal.unexpectedCharacter("\u{2009}")) { try Self.bounded("1\u{2009}234", "EUR") }
  }

  @Test func shouldHoldARateToSixDigitsBeforeTheSeparator() throws {
    #expect(try Self.rate("999999.99999999") == "999999.99999999")
    #expect(try Self.rate("0.00001234") == "0.00001234")
    #expect(throws: RateInputRefusal.aboveMaximum) { try Self.rate("1000000") }
    #expect(throws: RateInputRefusal.aboveMaximum) { try Self.rate("99999999999") }
    #expect(throws: RateInputRefusal.notPositive) { try Self.rate("0") }
    #expect(throws: RateInputRefusal.unreadable(.unexpectedCharacter("\u{00A0}"))) { try Self.rate("1\u{00A0}000") }
  }
}
