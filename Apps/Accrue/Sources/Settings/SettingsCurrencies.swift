import AccrueCore
import Foundation

nonisolated enum SettingsCurrencies {
  static let supported: [CurrencyCode] = [
    "EUR", "USD", "GBP", "NOK", "SEK", "DKK", "CHF", "JPY", "INR", "AED", "AUD", "CAD", "NZD", "SGD", "HKD", "PLN", "CZK", "ZAR", "BRL",
    "KWD", "BHD", "OMR", "JOD",
  ].compactMap(CurrencyCode.init)

  static func standard(for locale: Locale) -> CurrencyCode {
    if let code = locale.currency?.identifier, let currency = CurrencyCode(code), supported.contains(currency) { return currency }
    return supported[0]
  }

  /// A currency's name with its code: "Euro (EUR)".
  static func label(_ currency: CurrencyCode, locale: Locale = .current) -> String {
    guard let name = locale.localizedString(forCurrencyCode: currency.code) else { return currency.code }
    return String(localized: "\(name) (\(currency.code))", table: "Settings")
  }
}
