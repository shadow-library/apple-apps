import Foundation
import ShadowCore

/// The fields a supported completed-debit alert can suggest. The message, account fragment and reference are discarded after parsing.
public struct BankMessageExpense: Sendable, Hashable {
  public let amountMinor: Int64
  public let currency: CurrencyCode
  public let occurredOn: LocalDate
  public let merchant: String
  /// HDFC's UPI reference, scoped to the source account suffix and transaction date, represented by an opaque expense ID.
  public let referencedID: UUID?

  public enum Reading: Sendable, Equatable {
    case debit(BankMessageExpense)
    case notADebit
    case unsupported
  }

  public static let maximumMessageBytes = 2_048

  public static func read(_ message: String) -> Reading {
    guard message.utf8.count <= maximumMessageBytes else { return .unsupported }
    let text = message.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    if text.contains(
      #/(?i)\b(?:otp|one[- ]time (?:password|passcode|code|pin)|verification code|authentication code|authori[sz]ation code|declined|failed|pending|reversed|refunded)\b/#)
    {
      return .notADebit
    }
    if let upi = text.wholeMatch(
      of:
        #/(?i)Sent (?:Rs\.|INR|₹) ?([0-9][0-9,.]*) From HDFC Bank A\/C \*([0-9]{4}) To (.{1,80}?) On ([0-9]{2}\/[0-9]{2}\/[0-9]{2}(?:[0-9]{2})?) Ref (?:No\.? )?([0-9]{12})\.?(?: Not You\? Call [0-9]{8,15}(?:\/SMS BLOCK UPI to [0-9]{8,15})?)?/#
    ) {
      let (_, amount, account, merchant, dateText, reference) = upi.output
      let parts = dateText.split(separator: "/").compactMap { Int($0) }
      guard parts.count == 3,
        let date = LocalDate(year: parts[2] < 100 ? 2000 + parts[2] : parts[2], month: parts[1], day: parts[0])
      else { return .unsupported }
      let id = derivedID("com.shadow.library.accruecore.bank-message-expense", "hdfc-upi|\(account)|\(date.isoString)|\(reference)")
      return debit(amount: amount, date: date, merchant: merchant, reference: id)
    }
    if let card = text.wholeMatch(
      of: #/(?i)(?:Rs\.|INR|₹) ?([0-9][0-9,.]*) spent on HDFC Bank Card (?:xx|\*)[0-9]{4} at (.{1,80}?) on ([0-9]{4}-[0-9]{2}-[0-9]{2})(?::[0-9]{2}:[0-9]{2}:[0-9]{2})?\.?/#),
      let date = LocalDate(isoString: String(card.3))
    {
      return debit(amount: card.1, date: date, merchant: card.2, reference: nil)
    }
    return .unsupported
  }

  private static func debit(amount: Substring, date: LocalDate, merchant: Substring, reference: UUID?) -> Reading {
    let merchant = merchant.trimmingCharacters(in: .whitespaces)
    guard !merchant.isEmpty, merchant.unicodeScalars.allSatisfy({ !$0.properties.isDefaultIgnorableCodePoint && !CharacterSet.controlCharacters.contains($0) }),
      let currency = CurrencyCode("INR"),
      let minor = try? AmountInput.boundedMinorUnits(String(amount), currency: currency, format: AmountFormat(decimalSeparator: ".", groupingSeparator: ","))
    else { return .unsupported }
    return .debit(BankMessageExpense(amountMinor: minor, currency: currency, occurredOn: date, merchant: merchant, referencedID: reference))
  }
}
