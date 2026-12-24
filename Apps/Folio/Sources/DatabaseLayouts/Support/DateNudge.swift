import FolioCore

/// One step a row can take in time.
nonisolated enum DateNudge: String, CaseIterable {
  case dayEarlier = "day-earlier"
  case dayLater = "day-later"
  case weekEarlier = "week-earlier"
  case weekLater = "week-later"
  case startEarlier = "start-earlier"
  case startLater = "start-later"
  case endEarlier = "end-earlier"
  case endLater = "end-later"
  case removeDate = "remove"

  /// The days a row has after the step; nil when it takes the row's date away. A row never gets shorter than a day.
  func days(of row: DatedRow) -> ClosedRange<CivilDate>? {
    switch self {
    case .dayEarlier: row.first.adding(days: -1)...row.last.adding(days: -1)
    case .dayLater: row.first.adding(days: 1)...row.last.adding(days: 1)
    case .weekEarlier: row.first.adding(days: -7)...row.last.adding(days: -7)
    case .weekLater: row.first.adding(days: 7)...row.last.adding(days: 7)
    case .startEarlier: row.first.adding(days: -1)...row.last
    case .startLater: min(row.first.adding(days: 1), row.last)...row.last
    case .endEarlier: row.first...max(row.last.adding(days: -1), row.first)
    case .endLater: row.first...row.last.adding(days: 1)
    case .removeDate: nil
    }
  }

  func changes(_ row: DatedRow) -> Bool { days(of: row) != row.first...row.last }

  /// Whether the row keeps its length, which a move leaves to the dates it has.
  var isMove: Bool {
    switch self {
    case .dayEarlier, .dayLater, .weekEarlier, .weekLater: true
    default: false
    }
  }
}
