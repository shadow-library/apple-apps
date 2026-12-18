import Foundation
import ShadowCore

/// The European Central Bank quotes no currency its central bank fixes to the US dollar, so a pair naming one is asked through the dollar and scaled
/// by the fixed rate, and a pair of two is worked out without asking. A pair naming none passes through untouched. Kuwait's dinar follows a basket,
/// not the dollar, so it is not here: its expenses wait for a rate the owner types.
public struct PeggedRatesClient: RatesClient {
  /// Units of each currency per US dollar, as its central bank fixes them.
  public static let pegs: [CurrencyCode: Decimal] = [
    currency("AED"): decimal("3.6725"), currency("BHD"): decimal("0.376"), currency("OMR"): decimal("0.3845"), currency("JOD"): decimal("0.709"),
  ]
  static let dollar = currency("USD")

  private static let posix = Locale(identifier: "en_US_POSIX")

  private let wrapped: any RatesClient

  public init(_ wrapped: any RatesClient) {
    self.wrapped = wrapped
  }

  public func rates(for pairs: Set<CurrencyPair>, on date: LocalDate) async throws(RatesClientError) -> [CurrencyPair: DecimalText] {
    let asked = Set(pairs.map(Self.throughDollar).filter { $0.base != $0.quote })
    let answered = asked.isEmpty ? [:] : try await wrapped.rates(for: asked, on: date)
    var rates = [CurrencyPair: DecimalText]()
    for pair in pairs {
      let through = Self.throughDollar(pair)
      if through == pair {
        if let rate = answered[pair] { rates[pair] = rate }
        continue
      }
      let dollarRate: DecimalText? = through.base == through.quote ? DecimalText("1") : answered[through]
      if let dollarRate, let rate = Self.scaled(dollarRate, from: pair) { rates[pair] = rate }
    }
    return rates
  }

  static func throughDollar(_ pair: CurrencyPair) -> CurrencyPair {
    CurrencyPair(base: pegs[pair.base] == nil ? pair.base : dollar, quote: pegs[pair.quote] == nil ? pair.quote : dollar)
  }

  /// One `pair.base` in `pair.quote`: out of the base's peg into dollars, across at `dollarRate`, then into the quote's peg. It keeps every place a
  /// rate may hold, so the one rounding that counts is `RateFiller`'s into ``ExchangeRate/storedScale``.
  static func scaled(_ dollarRate: DecimalText, from pair: CurrencyPair) -> DecimalText? {
    guard let across = Decimal(string: dollarRate.text, locale: posix) else { return nil }
    var exact = across * (pegs[pair.quote] ?? 1) / (pegs[pair.base] ?? 1)
    var rounded = Decimal()
    NSDecimalRound(&rounded, &exact, ExchangeRate.maximumScale, .plain)
    guard rounded > 0 else { return nil }
    return DecimalText(rounded.description)
  }

  private static func decimal(_ text: String) -> Decimal {
    guard let value = Decimal(string: text, locale: posix) else { preconditionFailure("\(text) is a decimal") }
    return value
  }

  private static func currency(_ code: String) -> CurrencyCode {
    guard let currency = CurrencyCode(code) else { preconditionFailure("\(code) is an ISO 4217 code") }
    return currency
  }
}
