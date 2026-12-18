import Foundation

/// The limits typed writes hold amounts and rates to, whoever asks. Writes that carry what another device or an export already holds (sync, restore,
/// import, a cycle's expense) never go through them.
public enum AmountLimits {
  public static func check(_ minor: Int64, currency: CurrencyCode, requiresPositive: Bool) throws(FinanceError) {
    guard !requiresPositive || minor > 0 else { throw .amountNotPositive(minor) }
    let maximum: Int64
    do throws(AmountInputRefusal) {
      maximum = try AmountInput.maximumMinorUnits(of: currency)
    } catch {
      throw .unknownCurrency(currency)
    }
    guard minor <= maximum else { throw .amountAboveMaximum(maximumMinor: maximum) }
  }

  public static func check(rate: DecimalText) throws(FinanceError) {
    let exchange = try ExchangeRate(rate)
    guard String(exchange.significand).count - exchange.scale <= RateInput.maximumWholeDigits else { throw .rateAboveMaximum(rate) }
  }
}
