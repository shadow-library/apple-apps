import Foundation
import MemoirCore
import Testing

@testable import Memoir

@MainActor
@Suite("SettingsCurrencies and TimeZoneList", TestTimeLimit.quick)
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

  @Test("should order the home currency first and the three-decimal ones in the offered order")
  func ordersOffered() throws {
    let home = try #require(CurrencyCode("EUR"))
    let kuwaiti = try #require(CurrencyCode("KWD"))
    let bahraini = try #require(CurrencyCode("BHD"))
    #expect(SettingsCurrencies.ordered([home, bahraini, kuwaiti], home: home) == [home, kuwaiti, bahraini])
  }

  @Test("should start the time zone list at the chosen zone, else the device's, and nowhere when neither is listed")
  func startsAtTheSelection() {
    let zones = TimeZoneList.matching("", including: ["Europe/Berlin", "Asia/Kolkata"])
    #expect(TimeZoneList.initialRow(selected: "Europe/Berlin", deviceZone: "Asia/Kolkata", in: zones) == "Europe/Berlin")
    #expect(TimeZoneList.initialRow(selected: nil, deviceZone: "Asia/Kolkata", in: zones) == "Asia/Kolkata")
    #expect(TimeZoneList.initialRow(selected: "Europe/Berlin", deviceZone: "Asia/Kolkata", in: ["Africa/Abidjan"]) == nil)
    #expect(zones.first == "Africa/Abidjan")
  }

  @Test("should find a zone by its shown name or its identifier and keep the chosen zone listed")
  func searchesZones() {
    #expect(TimeZoneList.matching("new york", including: []).contains("America/New_York"))
    #expect(TimeZoneList.matching("new_york", including: []).contains("America/New_York"))
    #expect(TimeZoneList.matching("zzzz", including: []).isEmpty)
    #expect(TimeZoneList.matching("berlin", including: ["Europe/Berlin"]).filter { $0 == "Europe/Berlin" }.count == 1)
  }
}
