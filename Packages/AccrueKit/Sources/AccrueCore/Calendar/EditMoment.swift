import Foundation
import ShadowStore

/// When a write happens: its instant, and the day it is on this device at that instant.
public struct EditMoment: Sendable, Hashable {
  public let instantMillis: Int64
  public let today: LocalDate

  public init(instantMillis: Int64, today: LocalDate) {
    self.instantMillis = instantMillis
    self.today = today
  }

  public init(_ instant: Date, in zone: TimeZone) throws(FinanceError) {
    guard let millis = Int64(exactly: (instant.timeIntervalSince1970 * 1000).rounded(.down)), let today = try? DayClock(timeZone: zone).localDate(at: millis) else {
      throw .dateOutOfRange
    }
    self.init(instantMillis: millis, today: today)
  }
}
