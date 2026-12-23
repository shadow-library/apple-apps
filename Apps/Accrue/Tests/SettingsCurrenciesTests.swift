import AccrueCore
import Foundation
import Testing

@testable import Accrue

@MainActor
@Suite("SettingsCurrencies", TestTimeLimit.quick)
struct SettingsCurrenciesTests {
  private static let english = Locale(identifier: "en_GB")

  @Test("should offer every three-decimal currency the core handles that a Gulf owner spends in, each with three places")
  func offersThreeDecimalCurrencies() throws {
    for code in ["KWD", "BHD", "OMR", "JOD"] {
      let currency = try #require(CurrencyCode(code))
      #expect(SettingsCurrencies.supported.contains(currency), "\(code)")
      #expect(MoneyText.exponent(of: currency) == 3, "\(code)")
    }
    let kuwaiti = try #require(CurrencyCode("KWD"))
    #expect(MoneyText.formatted(12_345, kuwaiti, locale: Self.english).contains("12.345"))
    let format = AmountFormat(locale: Self.english)
    #expect(try AmountInput.minorUnits("12.345", currency: kuwaiti, format: format) == 12_345)
  }

  @Test("should keep every offered currency known to the core and list each once")
  func offersKnownCurrenciesOnce() {
    #expect(Set(SettingsCurrencies.supported).count == SettingsCurrencies.supported.count)
    #expect(SettingsCurrencies.supported.allSatisfy { MoneyText.exponent(of: $0) != nil })
  }
}
