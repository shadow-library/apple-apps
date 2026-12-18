import ShadowCore

public enum CalendarError: ShadowError, Equatable {
  case dateOutOfRange
  case minuteOfDayOutOfRange(Int)
  case billingDayOutOfRange(Int)

  public var code: String {
    switch self {
    case .dateOutOfRange: "accrue_calendar.date_out_of_range"
    case .minuteOfDayOutOfRange: "accrue_calendar.minute_of_day_out_of_range"
    case .billingDayOutOfRange: "accrue_calendar.billing_day_out_of_range"
    }
  }

  public var errorDescription: String? {
    switch self {
    case .dateOutOfRange: "The date falls outside the years 0000 to 9999."
    case .minuteOfDayOutOfRange(let minute): "Minute \(minute) is not a minute of the day (0 to 1439)."
    case .billingDayOutOfRange(let day): "Billing day \(day) is not between 1 and 31."
    }
  }
}
