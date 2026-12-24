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

  /// What moves and by how many days; nil takes the date away.
  var step: (part: DatedRow.Part, days: Int)? {
    switch self {
    case .dayEarlier: (.whole, -1)
    case .dayLater: (.whole, 1)
    case .weekEarlier: (.whole, -7)
    case .weekLater: (.whole, 7)
    case .startEarlier: (.first, -1)
    case .startLater: (.first, 1)
    case .endEarlier: (.last, -1)
    case .endLater: (.last, 1)
    case .removeDate: nil
    }
  }

  /// The days a row has after the step; nil when it takes the row's date away.
  func days(of row: DatedRow) -> ClosedRange<CivilDate>? { step.map { row.days(moving: $0.part, by: $0.days) } }

  func changes(_ row: DatedRow) -> Bool { days(of: row) != row.first...row.last }
}
