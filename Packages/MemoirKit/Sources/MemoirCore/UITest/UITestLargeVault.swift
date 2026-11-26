import Foundation
import ShadowCore
import ShadowStore

/// Two years of a household's money for timing the screens: an expense or more every day in Home, kroner on Sundays, five trips (the last under way),
/// one month over Home's limit, every period that may close by the anchor closed, and three goals made after the last close.
enum UITestLargeVault {
  static let homeLimitMinor: Int64 = 180_000
  static let kronerLimitMinor: Int64 = 200_000

  private struct Trip {
    let key: String
    let name: String
    let currency: CurrencyCode
    let from: LocalDate
    let through: LocalDate
    let rate: String
    let limitMinor: Int64
    let scale: Int64

    func covers(_ date: LocalDate) -> Bool { from <= date && date <= through }
  }

  private static let foodMerchants = ["Corner Café", "Noodle Bar", "Bakery on Elm Street", "Canteen", "Pizza Place", "Falafel Stand", "Tea House"]
  private static let shopMerchants = ["Bookshop on the Square", "Hardware Store", "Department Store", "Garden Centre", "Record Shop"]
  private static let tripMerchants = ["Harbour Café", "Old Town Bookshop", "Museum Shop", "Fish Bar", "Corner Grocer", "Night Market"]

  static func plan(today: LocalDate, into timeline: inout UITestTimeline) throws(CalendarError) {
    let euro = UITestContent.euro
    let kroner = UITestContent.kroner
    let start = try UITestContent.date(2024, 6, 1)
    let lastClosed = try UITestContent.date(2026, 5, 1)
    let overspent = try UITestContent.date(2024, 11, 20)
    let trips = try plannedTrips()
    var money = UITestMoney(home: euro, homeLimitMinor: homeLimitMinor, start: start)
    let kronerBudget = UITestBudget(
      id: timeline.ids.record(.budget, "kroner"), name: "Danish kroner", currency: kroner, limitMinor: kronerLimitMinor, period: .monthly, createdOn: start)
    let tripBudgets = try trips.map { trip throws(CalendarError) in
      UITestBudget(
        id: timeline.ids.record(.budget, trip.key), name: trip.name, currency: trip.currency, limitMinor: trip.limitMinor,
        period: .trip(from: trip.from, through: trip.through), createdOn: try UITestContent.day(trip.from, -7))
    }
    money.budgets = [kronerBudget] + tripBudgets
    var draws = UITestDraws(seed: timeline.ids.record(.expense, "amounts"))
    var saturdays = 0
    for offset in 0..<today.days(since: start) {
      guard let date = start.adding(days: offset) else { throw .dateOutOfRange }
      let key = date.isoString
      if let trip = trips.first(where: { $0.covers(date) }) {
        let food = UITestContent.category("food")
        let other = UITestContent.category(offset.isMultiple(of: 2) ? "shopping" : "transport")
        money.rate(trip.currency, on: date, trip.rate)
        money.expenses += [
          UITestContent.expense(
            "trip-\(key)-food", date, 760, draws.amount(1_500...4_500) * trip.scale, trip.currency, food, merchant: tripMerchants[offset % tripMerchants.count]),
          UITestContent.expense(
            "trip-\(key)-other", date, 1150, draws.amount(1_000...6_000) * trip.scale, trip.currency, other,
            merchant: tripMerchants[(offset + 3) % tripMerchants.count]),
        ]
        continue
      }
      money.expenses.append(
        UITestContent.expense(
          "food-\(key)", date, 1230, draws.amount(350...1_650), euro, UITestContent.category("food"), merchant: foodMerchants[offset % foodMerchants.count]))
      if offset.isMultiple(of: 3) {
        money.expenses.append(
          UITestContent.expense("groceries-\(key)", date, 1100, draws.amount(3_500...7_500), euro, UITestContent.category("groceries"), merchant: "Market Hall"))
      }
      switch date.weekday {
      case .monday, .tuesday, .wednesday, .thursday, .friday:
        money.expenses.append(UITestContent.expense("transport-\(key)", date, 500, 300, euro, UITestContent.category("transport"), note: "Bus fare"))
      case .saturday:
        var shopping = UITestContent.expense(
          "shopping-\(key)", date, 1140, draws.amount(1_500...6_500), euro, UITestContent.category("shopping"), merchant: shopMerchants[saturdays % shopMerchants.count])
        if saturdays.isMultiple(of: 5) { shopping.refundedMinor = shopping.amountMinor / 2 }
        money.expenses.append(shopping)
        saturdays += 1
      case .sunday:
        money.rate(kroner, on: date, UITestContent.kronerRate)
        money.expenses.append(
          UITestContent.expense("kroner-\(key)", date, 1300, draws.amount(9_000...32_000), kroner, UITestContent.category("food"), merchant: "Ferry café"))
      }
      if date.day == 18 {
        money.expenses.append(UITestContent.expense("bills-\(key)", date, 1000, 6_500, euro, UITestContent.category("bills"), merchant: "Phone and internet"))
      }
      if date == overspent {
        money.expenses.append(
          UITestContent.expense("repair-\(key)", date, 960, 85_000, euro, UITestContent.category("shopping"), merchant: "Laptop repair", note: "New screen"))
      }
    }
    try money.closeMonths(of: HomeBudget.id, currency: euro, limitMinor: homeLimitMinor, from: start, through: lastClosed)
    try money.closeMonths(of: kronerBudget.id, currency: kroner, limitMinor: kronerLimitMinor, from: start, through: lastClosed)
    for trip in tripBudgets {
      guard case .trip(_, let through) = trip.period, let closeDay = through.adding(days: BudgetThresholds.closeGraceDays + 1), closeDay <= today else { continue }
      try money.closeTrip(trip)
    }
    money.goals += [
      UITestGoal(
        id: timeline.ids.record(.goal, "kitchen"),
        draft: GoalDraft(name: "Kitchen renovation", symbol: "hammer", targetMinor: 600_000, targetDate: try UITestContent.date(2027, 6, 1)),
        createdOn: try UITestContent.date(2026, 6, 5)),
      UITestGoal(
        id: timeline.ids.record(.goal, "road-bike"), draft: GoalDraft(name: "Road bike", symbol: "bicycle", targetMinor: 150_000),
        createdOn: try UITestContent.date(2026, 6, 6)),
      UITestGoal(
        id: timeline.ids.record(.goal, "buffer"), draft: GoalDraft(name: "Emergency buffer", symbol: "umbrella", targetMinor: 300_000),
        createdOn: try UITestContent.date(2026, 6, 7)),
    ]
    money.add(to: &timeline, settings: UITestContent.settings(scoredFrom: start), zone: MemoirUITestScenario.timeZoneIdentifier)
  }

  private static func plannedTrips() throws(CalendarError) -> [Trip] {
    let date = UITestContent.date
    return [
      Trip(
        key: "london", name: "London", currency: UITestContent.currency("GBP"), from: try date(2024, 8, 10), through: try date(2024, 8, 17), rate: "1.18",
        limitMinor: 120_000, scale: 1),
      Trip(
        key: "zermatt", name: "Zermatt", currency: UITestContent.currency("CHF"), from: try date(2025, 2, 14), through: try date(2025, 2, 19), rate: "1.06",
        limitMinor: 150_000, scale: 1),
      Trip(
        key: "new-york", name: "New York", currency: UITestContent.currency("USD"), from: try date(2025, 7, 5), through: try date(2025, 7, 18), rate: "0.92",
        limitMinor: 300_000, scale: 1),
      Trip(
        key: "stockholm", name: "Stockholm", currency: UITestContent.currency("SEK"), from: try date(2025, 12, 27), through: try date(2026, 1, 3), rate: "0.0871",
        limitMinor: 1_500_000, scale: 11),
      Trip(
        key: "edinburgh", name: "Edinburgh", currency: UITestContent.currency("GBP"), from: try date(2026, 6, 12), through: try date(2026, 6, 18), rate: "1.17",
        limitMinor: 100_000, scale: 1),
    ]
  }
}

/// SplitMix64 from a derived seed, so the large vault's amounts look varied and are the same on every run.
struct UITestDraws {
  private var state: UInt64

  init(seed: UUID) {
    state = withUnsafeBytes(of: seed.uuid) { $0.loadUnaligned(as: UInt64.self) }
  }

  /// A multiple of ten in `range`.
  mutating func amount(_ range: ClosedRange<Int64>) -> Int64 {
    let steps = UInt64(range.upperBound - range.lowerBound) / 10 + 1
    return range.lowerBound + Int64(next() % steps) * 10
  }

  private mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var mixed = state
    mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
    mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
    return mixed ^ (mixed >> 31)
  }
}
