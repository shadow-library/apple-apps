import Foundation
import ShadowCore
import ShadowStore

/// The scenarios other than the large vault. Home's months spend on the same eight days the demo uses, and every other day up to yesterday is logged
/// "no spend" except one in nine, so each month is covered well past the scoring threshold.
enum UITestContent {
  static let euro = currency("EUR")
  static let kroner = currency("DKK")
  static let homeLimitMinor: Int64 = 150_000
  static let kronerRate = "0.1341"

  private struct Slot {
    let day: Int
    let minute: Int
    let category: String
    let merchant: String
    let permille: Int64
  }

  private static let slots = [
    Slot(day: 2, minute: 1100, category: "groceries", merchant: "Market Hall", permille: 190),
    Slot(day: 5, minute: 1250, category: "food", merchant: "Corner Café", permille: 70),
    Slot(day: 8, minute: 530, category: "transport", merchant: "Transit pass", permille: 110),
    Slot(day: 11, minute: 1140, category: "shopping", merchant: "Bookshop on the Square", permille: 130),
    Slot(day: 14, minute: 1100, category: "groceries", merchant: "Market Hall", permille: 170),
    Slot(day: 18, minute: 1000, category: "bills", merchant: "Phone and internet", permille: 100),
    Slot(day: 22, minute: 1230, category: "food", merchant: "Noodle Bar", permille: 80),
    Slot(day: 26, minute: 1110, category: "groceries", merchant: "Market Hall", permille: 150),
  ]

  static func everythingDefault(today: LocalDate, into timeline: inout UITestTimeline) throws(CalendarError) {
    var money = UITestMoney(home: euro, homeLimitMinor: homeLimitMinor, start: today)
    money.addDefaultPresets(timeline.ids)
    money.budgets.append(
      UITestBudget(id: timeline.ids.record(.budget, "kroner"), name: "Danish kroner", currency: kroner, limitMinor: 400_000, period: .monthly, createdOn: today))
    money.rate(kroner, on: today, kronerRate)
    let walk = timeline.ids.record(.quest, "walk")
    let start = try RecurrenceRule(frequency: .daily, startDate: today)
    money.add(to: &timeline, settings: settings(scoredFrom: today), zone: MemoirUITestScenario.timeZoneIdentifier) { moment, transaction in
      try createQuest(walk, "Morning walk", .routine, at: 450, minutes: 30, stat: .body, recurrence: start, issuer: moment.issuer, in: &transaction)
    }
  }

  static func moneyHistory(today: LocalDate, into timeline: inout UITestTimeline) throws(CalendarError) {
    let start = try date(2026, 1, 1)
    let trip = UITestBudget(
      id: timeline.ids.record(.budget, "trip"), name: "Copenhagen weekend", currency: kroner, limitMinor: 250_000,
      period: .trip(from: try date(2026, 6, 12), through: try date(2026, 6, 18)), createdOn: try date(2026, 6, 10))
    var money = try homeMonths(start: start, spends: [118_000, 104_000, 96_000, 99_000, 92_000], openSpendMinor: 100_000, today: today, skipping: trip)
    money.addDefaultPresets(timeline.ids)
    money.budgets.append(trip)
    money.refund("home-2026-06-02", 1_250)
    let pets = category("pets")
    let hobbies = category("hobbies")
    money.categories += [
      UITestCategory(key: pets, label: "Pets", essential: true, on: start), UITestCategory(key: hobbies, label: "Hobbies", essential: false, on: start),
    ]
    money.expenses += [
      expense("pets-2026-06-07", try date(2026, 6, 7), 1050, 3_200, euro, pets, merchant: "Pet shop"),
      expense("hobbies-2026-06-09", try date(2026, 6, 9), 1140, 1_800, euro, hobbies, merchant: "Climbing gym"),
      expense("trip-2026-06-12-food", try date(2026, 6, 12), 780, 8_500, kroner, category("food"), merchant: "Torvehallerne"),
      expense("trip-2026-06-12-shopping", try date(2026, 6, 12), 1140, 22_000, kroner, category("shopping"), merchant: "Design store"),
      expense("trip-2026-06-13-transport", try date(2026, 6, 13), 600, 2_400, kroner, category("transport"), note: "Metro day ticket"),
      expense("trip-2026-06-14-food", try date(2026, 6, 14), 1230, 14_500, kroner, category("food"), merchant: "Smørrebrød lunch"),
      expense("trip-2026-06-15-food", try date(2026, 6, 15), 540, 4_800, kroner, category("food"), merchant: "Bakery"),
    ]
    for day in 12...15 { money.rate(kroner, on: try date(2026, 6, day), kronerRate) }
    money.goals += [
      UITestGoal(
        id: timeline.ids.record(.goal, "lisbon"),
        draft: GoalDraft(name: "Weekend in Lisbon", symbol: "airplane", targetMinor: 80_000, targetDate: try date(2026, 12, 1)), createdOn: try date(2026, 6, 5)),
      UITestGoal(
        id: timeline.ids.record(.goal, "headphones"), draft: GoalDraft(name: "Headphones", symbol: "headphones", targetMinor: 50_000), createdOn: try date(2026, 6, 6)),
    ]
    try finish(&money, closingThrough: try date(2026, 5, 1), today: today)
    money.add(to: &timeline, settings: settings(scoredFrom: start), zone: MemoirUITestScenario.timeZoneIdentifier)
  }

  static func goalReady(today: LocalDate, into timeline: inout UITestTimeline) throws(CalendarError) {
    var money = try homeMonths(start: try date(2026, 1, 1), spends: [118_000, 104_000, 96_000, 99_000, 92_000], openSpendMinor: 100_000, today: today)
    money.addDefaultPresets(timeline.ids)
    let bike = timeline.ids.record(.goal, "bike")
    money.goals.append(
      UITestGoal(id: bike, draft: GoalDraft(name: "New bike", symbol: "bicycle", targetMinor: 50_000), createdOn: try date(2026, 6, 5)))
    var purchase = expense("bike-shop", try date(2026, 6, 12), 1100, 48_000, euro, category("shopping"), merchant: "Bike shop")
    purchase.fromSavingsMinor = 48_000
    purchase.goal = bike
    money.expenses.append(purchase)
    try finish(&money, closingThrough: try date(2026, 5, 1), today: today)
    money.add(to: &timeline, settings: settings(scoredFrom: money.start), zone: MemoirUITestScenario.timeZoneIdentifier)
  }

  static func periodDue(today: LocalDate, into timeline: inout UITestTimeline) throws(CalendarError) {
    var money = try homeMonths(start: try date(2026, 2, 1), spends: [104_000, 97_000, 101_000, 94_000], openSpendMinor: 100_000, today: today)
    money.addDefaultPresets(timeline.ids)
    try finish(&money, closingThrough: try date(2026, 4, 1), today: today)
    money.add(to: &timeline, settings: settings(scoredFrom: money.start), zone: MemoirUITestScenario.timeZoneIdentifier)
  }

  static func dayTurn(today: LocalDate, into timeline: inout UITestTimeline) throws(CalendarError) {
    let start = try day(today, -7)
    var money = UITestMoney(home: euro, homeLimitMinor: homeLimitMinor, start: start)
    money.expenses += [
      expense("groceries-1", try day(today, -6), 1100, 5_640, euro, category("groceries"), merchant: "Market Hall"),
      expense("food-1", try day(today, -3), 1230, 1_450, euro, category("food"), merchant: "Corner Café"),
      expense("food-today", today, 780, 1_290, euro, category("food"), merchant: "Noodle Bar"),
    ]
    money.noSpend(from: start, through: try day(today, -1))
    let walk = timeline.ids.record(.quest, "walk")
    let lines = timeline.ids.record(.quest, "lines")
    let daily = try RecurrenceRule(frequency: .daily, startDate: start)
    money.add(to: &timeline, settings: settings(scoredFrom: start), zone: MemoirUITestScenario.timeZoneIdentifier) { moment, transaction in
      try createQuest(walk, "Morning walk", .routine, at: 450, minutes: 30, stat: .body, recurrence: daily, issuer: moment.issuer, in: &transaction)
      try createQuest(lines, "Write three lines", .anchor, at: 1260, minutes: 10, stat: .mind, recurrence: daily, issuer: moment.issuer, in: &transaction)
    }
    for offset in -7...0 {
      let date = try day(today, offset)
      if offset == -5 {
        timeline.at(date, 470) { moment, transaction in
          try moment.issuer.issue(.questSkip(QuestBreak(occurrence: Occurrence(quest: walk, date: date), reasonTag: .tooTired)), in: &transaction)
        }
      } else {
        timeline.at(date, 480) { moment, transaction in try moment.issuer.issue(.questComplete(Occurrence(quest: walk, date: date)), in: &transaction) }
      }
      timeline.at(date, 1265) { moment, transaction in try moment.issuer.issue(.questComplete(Occurrence(quest: lines, date: date)), in: &transaction) }
    }
    let journal = timeline.ids.record(.journal, today.isoString)
    timeline.at(today, 1320) { moment, transaction in
      let record = JournalEntryRecord(
        id: journal, date: moment.date, text: "Long day, but the walk this morning helped. Tomorrow starts early.", mood: 4, loggedAtMillis: moment.millis)
      try moment.issuer.issue(.journalSave(QuickLogEntry(id: record.id, date: record.date)), content: record, in: &transaction)
      try record.create(in: &transaction)
    }
    let meal = timeline.ids.record(.meal, today.isoString)
    timeline.at(today, 785) { moment, transaction in
      let record = MealRecord(id: meal, date: moment.date, name: "Noodle bar lunch", calories: 650, mealType: .known(.ateOut), loggedAtMillis: moment.millis)
      try moment.issuer.issue(.mealLog(QuickLogEntry(id: record.id, date: record.date)), content: record, in: &transaction)
      try record.create(in: &transaction)
    }
  }

  /// Home's complete months from `start`, one per spend, then the month holding `today` up to yesterday at `openSpendMinor` a month; no Home expense
  /// falls on a day of `trip`, which takes every expense of its dates.
  private static func homeMonths(start: LocalDate, spends: [Int64], openSpendMinor: Int64, today: LocalDate, skipping trip: UITestBudget? = nil) throws(CalendarError)
    -> UITestMoney
  {
    var money = UITestMoney(home: euro, homeLimitMinor: homeLimitMinor, start: start)
    let onTrip: (LocalDate) -> Bool = { date in
      guard case .trip(let from, let through)? = trip?.period else { return false }
      return from <= date && date <= through
    }
    for (index, total) in spends.enumerated() {
      guard let month = start.adding(months: index) else { throw .dateOutOfRange }
      money.expenses += try monthExpenses(month, totalMinor: total, before: today, skipping: onTrip)
    }
    guard let open = start.adding(months: spends.count) else { throw .dateOutOfRange }
    money.expenses += try monthExpenses(open, totalMinor: nil, nominalMinor: openSpendMinor, before: today, skipping: onTrip)
    return money
  }

  /// A complete month's slots share `totalMinor` by weight, the last taking what rounding left; an open month's slots before `before` each take their
  /// weight of `nominalMinor`.
  private static func monthExpenses(
    _ month: LocalDate, totalMinor: Int64?, nominalMinor: Int64 = 0, before: LocalDate, skipping: (LocalDate) -> Bool
  ) throws(CalendarError) -> [UITestExpense] {
    var placed = [(slot: Slot, date: LocalDate)]()
    for slot in slots {
      guard let date = month.adding(days: slot.day - 1) else { throw .dateOutOfRange }
      if date < before, !skipping(date) { placed.append((slot, date)) }
    }
    let weights = placed.reduce(Int64(0)) { $0 + $1.slot.permille }
    var remaining = totalMinor
    return placed.enumerated().map { index, entry in
      let amount: Int64
      if let left = remaining, let total = totalMinor {
        amount = index == placed.count - 1 ? left : Int64(Exact.roundHalfUp(Int128(total) * Int128(entry.slot.permille), Int128(weights)))
        remaining = left - amount
      } else {
        amount = Int64(Exact.roundHalfUp(Int128(nominalMinor) * Int128(entry.slot.permille), 1000))
      }
      return expense("home-\(entry.date.isoString)", entry.date, entry.slot.minute, amount, euro, category(entry.slot.category), merchant: entry.slot.merchant)
    }
  }

  /// Logs "no spend" up to yesterday, then closes Home's months from the account's first through `last`.
  private static func finish(_ money: inout UITestMoney, closingThrough last: LocalDate, today: LocalDate) throws(CalendarError) {
    let start = money.start
    money.noSpend(from: start, through: try day(today, -1)) { $0.days(since: start) % 9 == 4 }
    try money.closeMonths(of: HomeBudget.id, currency: euro, limitMinor: money.homeLimitMinor, from: start, through: last)
  }

  static func settings(scoredFrom: LocalDate) -> AccountSettingsRecord {
    AccountSettingsRecord(defaultCurrency: euro, enabledCurrencies: [euro, kroner], moneyScoredFrom: scoredFrom)
  }

  static func createQuest(
    _ id: UUID, _ name: String, _ strictness: Strictness, at start: Int?, minutes: Int, stat: StatAffinity, recurrence: RecurrenceRule, issuer: CommandIssuer,
    in transaction: inout WriteTransaction
  ) throws {
    let record = QuestRecord(id: id, name: name)
    let schedule = try QuestSchedule(strictness: strictness, startTimeMinutes: start, durationMinutes: minutes, statAffinity: stat, recurrence: recurrence)
    try issuer.issue(.questCreate(QuestCreation(questId: id, schedule: schedule)), content: record, in: &transaction)
    try record.create(in: &transaction)
  }

  static func expense(
    _ key: String, _ date: LocalDate, _ minute: Int, _ amountMinor: Int64, _ currency: CurrencyCode, _ category: CategoryKey, merchant: String? = nil,
    note: String? = nil
  ) -> UITestExpense {
    UITestExpense(key: key, date: date, minute: minute, amountMinor: amountMinor, currency: currency, category: category, merchant: merchant, note: note)
  }

  static func date(_ year: Int, _ month: Int, _ day: Int) throws(CalendarError) -> LocalDate {
    guard let date = LocalDate(year: year, month: month, day: day) else { throw .dateOutOfRange }
    return date
  }

  static func day(_ date: LocalDate, _ offset: Int) throws(CalendarError) -> LocalDate {
    guard let moved = date.adding(days: offset) else { throw .dateOutOfRange }
    return moved
  }

  static func currency(_ code: String) -> CurrencyCode {
    guard let currency = CurrencyCode(code) else { preconditionFailure("\(code) is an ISO 4217 code") }
    return currency
  }

  static func category(_ key: String) -> CategoryKey {
    guard let category = CategoryKey(key) else { preconditionFailure("\(key) is a category key") }
    return category
  }
}
