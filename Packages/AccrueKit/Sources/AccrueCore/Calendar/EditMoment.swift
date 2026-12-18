import Foundation
import ShadowStore

/// When a write happens: its instant, and the account's day at that instant.
public struct EditMoment: Sendable, Hashable {
  public let instantMillis: Int64
  public let today: LocalDate

  public init(instantMillis: Int64, today: LocalDate) {
    self.instantMillis = instantMillis
    self.today = today
  }

  public init(_ instant: Date, zone: AccountZone, device: TimeZone) throws(FinanceError) {
    guard let millis = Int64(exactly: (instant.timeIntervalSince1970 * 1000).rounded(.down)), let today = try? zone.clock(device: device).localDate(at: millis) else {
      throw .dateOutOfRange
    }
    self.init(instantMillis: millis, today: today)
  }

  public static func read(_ instant: Date, device: TimeZone, in transaction: borrowing WriteTransaction) throws(FinanceError) -> EditMoment {
    try EditMoment(instant, zone: AccountZone(settings: try FinanceLedger.settings(in: transaction)), device: device)
  }
}
