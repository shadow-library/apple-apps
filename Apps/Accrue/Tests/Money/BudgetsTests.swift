import AccrueCore
import Foundation
import ShadowAppShell
import ShadowCore
import ShadowStore
import Testing

@testable import Accrue

@MainActor
enum BudgetFixture {
  static let english = MoneyFixture.english

  @discardableResult
  static func create(_ context: AccrueScreenContext, _ draft: BudgetDraft) async throws -> UUID {
    let id = UUID.v7(at: context.clock.now())
    try await context.writer.write { _, transaction in _ = try BudgetEdits.create(draft, id: id, today: TestClock.day0, in: &transaction) }
    return id
  }

  static func limit(_ context: AccrueScreenContext, _ minor: Int64) async throws {
    try await context.writer.write { _, transaction in _ = try BudgetEdits.update(MoneyFixture.main, today: TestClock.day0, in: &transaction) { $0.limitMinor = minor } }
  }

  static func trip(_ name: String, from: Int, through: Int, currency: CurrencyCode = MoneyFixture.euro, limit: Int64 = 50_000) -> BudgetDraft {
    BudgetDraft(name: name, currency: currency, limitMinor: limit, period: .trip(from: TestClock.day(from), through: TestClock.day(through)))
  }

  static func standings(_ context: AccrueScreenContext) async throws -> BudgetStandings {
    try await MoneyReads.budgetStandings(in: context.store, today: TestClock.day0)
  }

  static func row(_ context: AccrueScreenContext, _ id: UUID = MoneyFixture.main) async throws -> BudgetRowContent {
    BudgetRowContent(try #require(try await standings(context).standing(of: id)), locale: english)
  }

  static func formOptions(_ context: AccrueScreenContext) async throws -> BudgetFormOptions {
    try await BudgetFormOptions.load(context)
  }

  static func form(_ context: AccrueScreenContext, editing id: UUID? = nil, plansTrip: Bool = false) async throws -> BudgetForm {
    let options = try await formOptions(context)
    guard let id else { return BudgetForm(plansTrip: plansTrip, options: options, context: context, locale: english) }
    return BudgetForm(editing: try #require(options.standings.standing(of: id)?.budget), options: options, context: context, locale: english)
  }

  static func budget(_ context: AccrueScreenContext, _ id: UUID) async throws -> BudgetRecord? {
    try await context.store.read { transaction in try BudgetRecord.read(id: id, in: transaction).entry?.record }
  }

  static func money(_ minor: Int64, _ currency: CurrencyCode = MoneyFixture.euro) -> String {
    MoneyText.formatted(minor, currency, locale: english)
  }
}

@MainActor
@Suite("Budgets rail", TestTimeLimit.standard)
struct BudgetsRailTests {
  @Test("should name a monthly budget by its currency until the owner names it, and stand without a limit")
  func namesByCurrency() async throws {
    let context = try await MoneyFixture.context()
    let row = try await BudgetFixture.row(context)
    #expect(row.title == BudgetCopy.monthlyName(MoneyFixture.euro) && row.kind == "Monthly · EUR")
    #expect(BudgetCopy.monthlyName(MoneyFixture.krone, locale: MoneyFixture.english) == "Norwegian Krone")
    #expect(row.status == String(localized: "No limit set", table: "Money"))
    #expect(row.tone == .neutral && row.progress == nil)
    #expect(BudgetSummary(try await BudgetFixture.standings(context)).value == String(localized: "No limits set", table: "Money"))

    let form = try await BudgetFixture.form(context, editing: MoneyFixture.main)
    #expect(form.name.isEmpty)
    form.name = "Everyday"
    #expect(await form.save() == MoneyFixture.main)
    #expect(try await BudgetFixture.row(context).title == "Everyday")
    let cleared = try await BudgetFixture.form(context, editing: MoneyFixture.main)
    cleared.name = " "
    #expect(cleared.nameIssue == nil)
    #expect(await cleared.save() == MoneyFixture.main)
    #expect(try await BudgetFixture.row(context).title == BudgetCopy.monthlyName(MoneyFixture.euro))
  }

  @Test(
    "should say each pace aloud with its symbol: on track, mostly spent, projected over and over",
    arguments: [
      (Int64(1_000), BudgetTone.success, "On track"), (10_000, .warning, "At risk: on pace to go over"), (85_000, .warning, "At risk: mostly spent"),
      (120_000, .danger, "Over by €200.00"),
    ])
  func readsEachPace(spent: Int64, tone: BudgetTone, status: String) async throws {
    let context = try await MoneyFixture.context()
    try await BudgetFixture.limit(context, 100_000)
    try await MoneyFixture.expense(context, spent)

    let row = try await BudgetFixture.row(context)
    #expect(row.status == status)
    #expect(row.tone == tone)
    #expect(tone.symbol != nil)
    #expect(row.amount == "\(BudgetFixture.money(spent)) of €1,000.00")
    #expect(row.accessibilityLabel.contains(status), "VoiceOver reads the pace")
    let safe = row.details.contains { $0.hasSuffix("a day to stay within") }
    #expect(safe == (tone != .danger), "nothing is safe to spend once over")
    #expect(row.details.contains { $0.hasPrefix("On pace for") } == (status == "At risk: on pace to go over"))
  }

  @Test("should show an upcoming trip's start and its daily allowance, and a pending limit")
  func readsATripAndPendingParts() async throws {
    let context = try await MoneyFixture.context(limitMinor: 100_000)
    try await BudgetFixture.limit(context, 150_000)
    let trip = try await BudgetFixture.create(context, BudgetFixture.trip("Lisbon", from: 5, through: 9))

    #expect(try await BudgetFixture.row(context).details.contains("Limit €1,500.00 from Apr 1, 2026"))
    let lisbon = try await BudgetFixture.row(context, trip)
    #expect(lisbon.title == "Lisbon")
    #expect(lisbon.details.first == "Starts in 5 days")
    #expect(lisbon.details.contains("€100.00 a day once it starts"))
  }

  @Test("should keep a trip that ended before this month off the rail but on the budgets screen")
  func hidesOldTrips() async throws {
    let context = try await MoneyFixture.context(budgets: [MoneyFixture.euro])
    let old = try await BudgetFixture.create(context, BudgetFixture.trip("Weekend", from: -3, through: -2))
    let current = try await BudgetFixture.create(context, BudgetFixture.trip("Now", from: -1, through: 2))
    let standings = try await BudgetFixture.standings(context)
    #expect(standings.budgets.map(\.id).first == MoneyFixture.main)
    #expect(Set(standings.budgets.map(\.id)) == [MoneyFixture.main, old, current])
    #expect(standings.shownOnRail.map(\.id) == [MoneyFixture.main, current])
    #expect(BudgetRowContent(try #require(standings.standing(of: old)), locale: BudgetFixture.english).details.first == "Ended Feb 28, 2026")
  }

  @Test("should count each expense only in the budget of its own currency")
  func keepsCurrenciesApart() async throws {
    let context = try await MoneyFixture.context(limitMinor: 100_000)
    try await MoneyFixture.expense(context, 10_000)
    try await MoneyFixture.expense(context, 29_900, MoneyFixture.krone)

    let standings = try await BudgetFixture.standings(context)
    #expect(standings.budgets.count == 2)
    #expect(standings.standing(of: MoneyFixture.main)?.spend.spentMinor == 10_000)
    #expect(standings.standing(of: MoneyFixture.kroner)?.spend.spentMinor == 29_900)
    let kroner = try await BudgetFixture.row(context, MoneyFixture.kroner)
    #expect(kroner.amount == "\(BudgetFixture.money(29_900, MoneyFixture.krone)) spent")
  }

  @Test("should count the budgets under way that are on track, at risk and over")
  func summarises() async throws {
    let context = try await MoneyFixture.context()
    try await BudgetFixture.limit(context, 100_000)
    let trip = try await BudgetFixture.create(context, BudgetFixture.trip("Now", from: -1, through: 2, limit: 1_000))
    try await MoneyFixture.expense(context, 5_000)
    try await BudgetFixture.create(context, BudgetFixture.trip("Later", from: 10, through: 12))

    let standings = try await BudgetFixture.standings(context)
    #expect(standings.standing(of: trip)?.pace == .over(byMinor: 4_000))
    let summary = BudgetSummary(standings)
    #expect(summary.value == "1 of 2 on track", "the trip not yet started is not measured")
    #expect(summary.caption == "1 over")
  }
}

@MainActor
@Suite("Budgets screen and form", TestTimeLimit.standard)
struct BudgetFormTests {
  @Test("should follow the standings and delete a trip or a monthly budget, leaving its expenses in none")
  func followsAndDeletes() async throws {
    let context = try await MoneyFixture.context(budgets: [MoneyFixture.euro])
    let expense = try await MoneyFixture.expense(context, 1_000)
    let model = BudgetsModel(context: context)
    let running = Task { await model.run() }
    defer { running.cancel() }
    _ = try await MoneyFixture.loaded(model.standings, "the euros") { $0.budgets.count == 1 }

    let trip = try await BudgetFixture.create(context, BudgetFixture.trip("Lisbon", from: 1, through: 4))
    _ = try await MoneyFixture.loaded(model.standings, "the trip") { $0.budgets.count == 2 }
    #expect(await model.delete(trip))
    _ = try await MoneyFixture.loaded(model.standings, "the trip gone") { $0.budgets.count == 1 }
    #expect(await model.delete(trip) == false)
    #expect(model.failure?.headline == WritingErrors.presented(FinanceError.budgetAbsent(trip))?.headline)

    #expect(await model.delete(MoneyFixture.main))
    _ = try await MoneyFixture.loaded(model.standings, "no budget") { $0.budgets.isEmpty }
    let detail = ExpenseDetailModel(id: expense.id, context: context)
    let following = Task { await detail.run() }
    defer { following.cancel() }
    try await TestClock.until("the expense in no budget") { detail.isUnbudgeted }
    #expect(detail.expense?.amountMinor == 1_000)
  }

  @Test("should give a currency whose budget was deleted a new monthly budget, which takes its expenses in again")
  func startsOverInACurrency() async throws {
    let context = try await MoneyFixture.context(budgets: [MoneyFixture.euro])
    try await MoneyFixture.expense(context, 1_000)
    #expect(await BudgetsModel(context: context).delete(MoneyFixture.main))
    let form = try await BudgetFixture.form(context)
    #expect(form.currencies.contains(MoneyFixture.euro))
    form.select(MoneyFixture.euro)

    let id = try #require(await form.save())

    #expect(id != MoneyFixture.main, "a deleted budget keeps its id")
    #expect(try await BudgetFixture.standings(context).standing(of: id)?.spend.spentMinor == 1_000)
  }

  @Test("should create a trip, refusing a blank name, reversed dates and a start further back than the backdating allows")
  func createsATrip() async throws {
    let context = try await MoneyFixture.context()
    let form = try await BudgetFixture.form(context, plansTrip: true)
    #expect(form.kind == .trip)
    #expect(!form.canSave, "nothing typed")
    form.name = "  "
    form.limitText = "500"
    #expect(form.nameIssue != nil && !form.canSave)
    form.name = " Lisbon "
    form.through = TestClock.day(-1)
    #expect(form.datesIssue == String(localized: "A trip ends on or after the day it starts.", table: "Money"))
    let earliest = try #require(TestClock.day0.adding(days: -BudgetEdits.tripBackdatingDays))
    #expect(form.earliestStart == earliest)
    form.from = try #require(earliest.adding(days: -1))
    form.through = TestClock.day(4)
    #expect(form.datesIssue == "A trip can start on \(MoneyDates.text(earliest, locale: BudgetFixture.english)) at the earliest.")
    #expect(!form.canSave)
    form.from = earliest
    #expect(form.canSave)

    let id = try #require(await form.save())
    let record = try #require(try await BudgetFixture.budget(context, id))
    #expect(record.name == "Lisbon")
    #expect(record.limitMinor == 50_000)
    #expect(record.period == .trip(from: earliest, through: TestClock.day(4)))
  }

  @Test("should refuse a trip that overlaps another, naming the trip it shares a day with")
  func refusesAnOverlap() async throws {
    let context = try await MoneyFixture.context()
    try await BudgetFixture.create(context, BudgetFixture.trip("Lisbon", from: 1, through: 4))
    let form = try await BudgetFixture.form(context, plansTrip: true)
    form.name = "Porto"
    form.limitText = "100"
    form.from = TestClock.day(3)
    form.through = TestClock.day(6)
    #expect(form.datesIssue == String(localized: "This trip shares a day with \("Lisbon"). Change the dates so they don’t overlap.", table: "Money"))
    #expect(!form.canSave)
    #expect(await form.save() == nil)
  }

  @Test("should fall back to the unnamed overlap refusal when the trip arrived after the form opened")
  func refusesAnOverlapItCannotName() async throws {
    let context = try await MoneyFixture.context()
    let form = try await BudgetFixture.form(context, plansTrip: true)
    try await BudgetFixture.create(context, BudgetFixture.trip("Lisbon", from: 1, through: 4))
    form.name = "Porto"
    form.limitText = "100"
    form.from = TestClock.day(3)
    form.through = TestClock.day(6)
    #expect(await form.save() == nil)
    #expect(form.failure?.headline == String(localized: "Trips can’t share a day. Change the dates so they don’t overlap.", table: "Writing"))
  }

  @Test("should offer a monthly budget only in a currency without one, needing neither name nor limit, and a trip in any, those budgeted first")
  func offersCurrencies() async throws {
    let context = try await MoneyFixture.context(budgets: [MoneyFixture.euro])
    let form = try await BudgetFixture.form(context)
    #expect(form.kind == .monthly && form.currency == CurrencyCode("USD"), "the locale's currency has no budget yet")
    #expect(!form.currencies.contains(MoneyFixture.euro) && form.currencies.contains(MoneyFixture.krone))
    form.select(MoneyFixture.euro)
    #expect(form.currency == CurrencyCode("USD"), "a second monthly budget in euros is not offered")
    form.select(MoneyFixture.krone)
    #expect(form.canSave)
    #expect(await form.save() == MoneyFixture.kroner, "every device makes the same first budget in a currency")
    let record = try #require(try await BudgetFixture.budget(context, MoneyFixture.kroner))
    #expect(record.period == .monthly && record.name == nil && record.limitMinor == nil)

    let next = try await BudgetFixture.form(context)
    #expect(!next.currencies.contains(MoneyFixture.krone))
    next.kind = .trip
    #expect(Set(next.currencies.prefix(2)) == [MoneyFixture.euro, MoneyFixture.krone])
    #expect(Set(next.currencies) == Set(SettingsCurrencies.supported) && next.currencies.count == SettingsCurrencies.supported.count)
    #expect(!next.canSave, "a trip needs a name and a limit")
    next.select(MoneyFixture.euro)
    next.kind = .monthly
    #expect(next.currency == next.currencies.first, "euros have their monthly budget")
  }

  @Test("should refuse a monthly budget whose currency got one after the form opened")
  func refusesATakenCurrency() async throws {
    let context = try await MoneyFixture.context(budgets: [MoneyFixture.euro])
    let form = try await BudgetFixture.form(context)
    form.select(MoneyFixture.krone)
    try await BudgetFixture.create(context, BudgetDraft(currency: MoneyFixture.krone, period: .monthly))

    #expect(await form.save() == nil)
    #expect(form.failure?.headline == "There’s already a monthly budget in that currency.")
  }

  @Test("should give a budget its first limit at once, after which a raise waits for next month's own change")
  func setsTheFirstLimit() async throws {
    let context = try await MoneyFixture.context()
    let first = try await BudgetFixture.form(context, editing: MoneyFixture.main)
    #expect(first.isEditing && !first.canChangeKindAndCurrency)
    first.limitText = "1000"
    #expect(first.limitChange == .applies(dropping: nil))
    #expect(try #require(await first.save()) == MoneyFixture.main)
    #expect(try await BudgetFixture.standings(context).standing(of: MoneyFixture.main)?.limitMinor == 100_000)
    #expect(try await BudgetFixture.budget(context, MoneyFixture.main)?.name == nil)

    let raise = try await BudgetFixture.form(context, editing: MoneyFixture.main)
    raise.limitText = "1500"
    #expect(raise.refusal == .limitChangedThisMonth)
    #expect(raise.limitNote == String(localized: "This month’s limit has already changed. Raise it again next month.", table: "Money"))
    #expect(!raise.canSave)
  }

  @Test("should stage a raise past the month's opening limit for next month, and drop it when set back")
  func stagesRaises() async throws {
    let context = try await MoneyFixture.context(limitMinor: 100_000)
    let raise = try await BudgetFixture.form(context, editing: MoneyFixture.main)
    #expect(raise.limitText == "1000.00")
    raise.limitText = "1500"
    let april = try #require(LocalDate(year: 2026, month: 4, day: 1))
    #expect(raise.limitChange == .staged(StagedAmount(amountMinor: 150_000, from: april), keeping: 100_000))
    #expect(raise.limitNote == "A raise waits for next month: the new limit starts on Apr 1, 2026, and this month keeps €1,000.00.")
    #expect(await raise.save() == MoneyFixture.main)
    let standing = try #require(try await BudgetFixture.standings(context).standing(of: MoneyFixture.main))
    #expect(standing.limitMinor == 100_000 && standing.pendingLimit == StagedAmount(amountMinor: 150_000, from: april))

    let back = try await BudgetFixture.form(context, editing: MoneyFixture.main)
    #expect(back.limitText == "1500.00", "the form shows the latest limit")
    back.limitText = "1000"
    #expect(back.limitChange == .applies(dropping: StagedAmount(amountMinor: 150_000, from: april)))
    #expect(back.limitNote?.contains("is dropped") == true)
  }

  @Test("should refuse a second raise in a month past the opening limit before saving, with how far it can go")
  func refusesASecondRaise() async throws {
    let context = try await MoneyFixture.context(budgets: [MoneyFixture.euro])
    let kroner = try await BudgetFixture.create(context, BudgetDraft(name: "Kroner", currency: MoneyFixture.krone, limitMinor: 100_000, period: .monthly))
    let lower = try await BudgetFixture.form(context, editing: kroner)
    lower.limitText = "800"
    #expect(lower.limitChange == .applies(dropping: nil))
    #expect(await lower.save() == kroner)

    let raise = try await BudgetFixture.form(context, editing: kroner)
    raise.limitText = "900"
    #expect(raise.limitChange == .applies(dropping: nil), "back up within the opening limit")
    raise.limitText = "1200"
    #expect(raise.refusal == .limitChangedThisMonth)
    #expect(raise.limitNote?.contains("1,000.00") == true)
    #expect(!raise.canSave)
  }

  @Test("should keep a started trip's first day and refuse raising its limit, while lowering it is allowed")
  func locksAStartedTrip() async throws {
    let context = try await MoneyFixture.context()
    let trip = try await BudgetFixture.create(context, BudgetFixture.trip("Now", from: 0, through: 4))
    let form = try await BudgetFixture.form(context, editing: trip)
    #expect(form.isStartFixed && form.earliestStart == nil)
    form.limitText = "600"
    #expect(form.refusal == .tripLimitLocked && !form.canSave)
    form.limitText = "400"
    #expect(form.limitChange == .applies(dropping: nil))
    form.name = "Now and then"
    #expect(await form.save() == trip)
    #expect(try await BudgetFixture.budget(context, trip)?.limitMinor == 40_000)
    #expect(try await BudgetFixture.budget(context, trip)?.name == "Now and then")
  }

  @Test("should stage a first or lower one-off threshold for next month and clear it at once")
  func stagesTheThreshold() async throws {
    let context = try await MoneyFixture.context()
    try await BudgetFixture.limit(context, 100_000)
    let form = try await BudgetFixture.form(context, editing: MoneyFixture.main)
    #expect(form.currentThreshold == "€100.00", "a tenth of the limit while calibrating")
    form.oneOffText = "300"
    let april = try #require(LocalDate(year: 2026, month: 4, day: 1))
    #expect(form.thresholdChange == .staged(StagedAmount(amountMinor: 30_000, from: april), keeping: nil))
    #expect(form.thresholdNote != nil)
    #expect(await form.save() == MoneyFixture.main)
    #expect(try await BudgetFixture.budget(context, MoneyFixture.main)?.stagedOneOff == StagedAmount(amountMinor: 30_000, from: april))

    let clear = try await BudgetFixture.form(context, editing: MoneyFixture.main)
    #expect(clear.oneOffText == "300.00")
    clear.oneOffText = ""
    #expect(clear.thresholdChange == .applies(dropping: StagedAmount(amountMinor: 30_000, from: april)))
    form.oneOffText = "abc"
    #expect(form.oneOffIssue != nil && !form.canSave)
  }

  @Test("should save only the fields the owner moved, keeping a change written elsewhere while the form was open")
  func keepsConcurrentChanges() async throws {
    let context = try await MoneyFixture.context(budgets: [MoneyFixture.euro])
    let kroner = try await BudgetFixture.create(context, BudgetDraft(name: "Kroner", currency: MoneyFixture.krone, limitMinor: 100_000, period: .monthly))
    let form = try await BudgetFixture.form(context, editing: kroner)
    try await context.writer.write { _, transaction in
      _ = try BudgetEdits.update(kroner, today: TestClock.day0, in: &transaction) {
        $0.limitMinor = 80_000
        $0.oneOffFromMinor = 20_000
      }
    }
    form.name = "Norway"
    #expect(await form.save() == kroner)
    let record = try #require(try await BudgetFixture.budget(context, kroner))
    #expect(record.name == "Norway")
    let budget = try #require(try await BudgetFixture.standings(context).standing(of: kroner)?.budget)
    #expect(budget.limitMinor(on: TestClock.day0) == 80_000)
    #expect(BudgetDraft(budget, on: TestClock.day0).oneOffFromMinor == 20_000)
  }

  @Test("should reduce a monthly limit for the days on a trip once its toggle is on, and say so on the row and the form")
  func reducesForTrips() async throws {
    let context = try await MoneyFixture.context()
    try await BudgetFixture.limit(context, 100_000)
    let form = try await BudgetFixture.form(context, editing: MoneyFixture.main)
    #expect(form.offersTripReduction && !form.reducesForTrips && form.reductionCaption == nil)
    form.reducesForTrips = true
    #expect(form.hasChanges && form.canSave && form.reductionNote == nil && form.limitNote == nil)
    #expect(await form.save() == MoneyFixture.main)
    #expect(try await BudgetFixture.budget(context, MoneyFixture.main)?.reducesForTrips == true)

    let trip = try await BudgetFixture.create(context, BudgetFixture.trip("Oslo", from: 1, through: 10, currency: MoneyFixture.krone))
    #expect(try await BudgetFixture.standings(context).standing(of: MoneyFixture.main)?.limitMinor == 67_742, "€1,000 × 21 ÷ 31, halves up")
    let row = try await BudgetFixture.row(context)
    #expect(row.amount == "€0.00 of €677.42")
    #expect(row.details.contains("Reduced from €1,000.00 for 10 days on a trip"))
    #expect(try await BudgetFixture.form(context, editing: MoneyFixture.main).reductionCaption == "Reduced from €1,000.00 for 10 days on a trip")

    try await context.writer.write { _, transaction in
      _ = try BudgetEdits.update(trip, today: TestClock.day0, in: &transaction) { $0.period = .trip(from: TestClock.day(1), through: TestClock.day(1)) }
    }
    #expect(try await BudgetFixture.row(context).details.contains("Reduced from €1,000.00 for 1 day on a trip"))

    let off = try await BudgetFixture.form(context, editing: MoneyFixture.main)
    off.reducesForTrips = false
    #expect(await off.save() == MoneyFixture.main)
    #expect(try await BudgetFixture.standings(context).standing(of: MoneyFixture.main)?.limitMinor == 100_000)

    let new = try await BudgetFixture.form(context, plansTrip: true)
    new.limitText = "100"
    new.reducesForTrips = true
    #expect(new.kind == .trip && !new.offersTripReduction)
    #expect(new.draft?.reducesForTrips == false, "a trip is never reduced")
    new.kind = .monthly
    #expect(new.draft?.reducesForTrips == true)
  }

  @Test("should delete a trip or a monthly budget from its form")
  func deletesFromTheForm() async throws {
    let context = try await MoneyFixture.context()
    let trip = try await BudgetFixture.create(context, BudgetFixture.trip("Lisbon", from: 1, through: 4))
    for id in [trip, MoneyFixture.kroner] {
      let form = try await BudgetFixture.form(context, editing: id)
      #expect(form.deleteNote == nil)
      #expect(await form.delete())
      let entry = try await context.store.read { transaction in try BudgetRecord.read(id: id, in: transaction).entry }
      #expect(entry?.isRemoved == true)
    }
  }
}

@MainActor
@Suite("Budget chip", TestTimeLimit.standard)
struct BudgetChipTests {
  @Test("should prefill the chip by the assignment rule and say why: a trip in the currency, its monthly budget, or none")
  func prefillsByTheRule() async throws {
    let context = try await MoneyFixture.context()
    let trip = try await BudgetFixture.create(context, BudgetFixture.trip("Lisbon", from: 2, through: 4))
    let form = ExpenseForm(mode: .create, options: try await MoneyFixture.options(context), context: context, locale: BudgetFixture.english)
    let pick = form.budget
    #expect(pick.choices(currency: MoneyFixture.euro, on: TestClock.day0).map(\.id) == [MoneyFixture.main], "the trip does not cover today")
    #expect(Set(pick.choices(currency: MoneyFixture.euro, on: TestClock.day(3)).map(\.id)) == [MoneyFixture.main, trip])
    #expect(pick.choices(currency: MoneyFixture.krone, on: TestClock.day(3)).map(\.id) == [MoneyFixture.kroner], "only budgets in the expense's currency")

    let expect = { (currency: CurrencyCode, day: Int, budget: UUID, reason: BudgetAssignment.Reason) in
      let assignment = pick.assignment(currency: currency, on: TestClock.day(day))
      #expect(assignment == BudgetAssignment(budget: budget, reason: reason), "\(currency.code) on day \(day)")
    }
    expect(MoneyFixture.euro, 0, MoneyFixture.main, .monthly)
    expect(MoneyFixture.krone, 0, MoneyFixture.kroner, .monthly)
    expect(MoneyFixture.euro, 3, trip, .trip)
    expect(MoneyFixture.krone, 3, MoneyFixture.kroner, .monthly)
    #expect(pick.assignment(currency: MoneyFixture.yen, on: TestClock.day(3)) == nil)
    #expect(pick.explanation(currency: MoneyFixture.yen, on: TestClock.day0, locale: BudgetFixture.english) == "You have no budget in JPY. Add one in Budgets first.")
    #expect(pick.explanation(currency: MoneyFixture.euro, on: TestClock.day0, locale: BudgetFixture.english) == "It’s the monthly budget for EUR.")
    #expect(pick.explanation(currency: MoneyFixture.euro, on: TestClock.day(3), locale: BudgetFixture.english) == "The trip covers this date and is in EUR.")
  }

  @Test("should say when the budget chosen is in another currency than the expense")
  func explainsAnotherCurrency() async throws {
    let context = try await MoneyFixture.context()
    let form = ExpenseForm(mode: .create, options: try await MoneyFixture.options(context), context: context, locale: BudgetFixture.english)
    form.select(MoneyFixture.krone)
    form.budget.override = MoneyFixture.main

    #expect(form.assignedBudget?.id == MoneyFixture.kroner)
    let names = [MoneyFixture.euro, MoneyFixture.krone].map { BudgetCopy.monthlyName($0) }
    #expect(
      form.budget.explanation(currency: MoneyFixture.krone, on: TestClock.day0, locale: BudgetFixture.english)
        == "\(names[0]) isn’t in NOK, so this counts in \(names[1]).")
  }

  @Test("should save an override, say when its budget does not cover the date, and clear it back to the rule")
  func overridesAndClears() async throws {
    let context = try await MoneyFixture.context()
    let trip = try await BudgetFixture.create(context, BudgetFixture.trip("Lisbon", from: 0, through: 4))
    let form = ExpenseForm(mode: .create, options: try await MoneyFixture.options(context), context: context, locale: BudgetFixture.english)
    #expect(form.budget.assignment(currency: MoneyFixture.euro, on: TestClock.day0)?.budget == trip)
    form.amountText = "12"
    form.budget.override = MoneyFixture.main
    #expect(form.budget.explanation(currency: MoneyFixture.euro, on: TestClock.day0, locale: BudgetFixture.english) == "You chose this budget.")
    let id = try #require(await form.save())
    let saved = try #require(try await MoneyFixture.expenseEntries(context).first { $0.record.id == id }?.record)
    #expect(saved.budget == MoneyFixture.main)

    let edit = ExpenseForm(mode: .edit(saved), options: try await MoneyFixture.options(context), context: context, locale: BudgetFixture.english)
    #expect(edit.budget.override == MoneyFixture.main && !edit.hasChanges)
    edit.budget.override = trip
    edit.occurredOn = TestClock.day(-1)
    #expect(
      edit.budget.explanation(currency: MoneyFixture.euro, on: TestClock.day(-1), locale: BudgetFixture.english)
        == "Lisbon doesn’t cover Mar 1, 2026, so this counts in \(BudgetCopy.monthlyName(MoneyFixture.euro)).")
    edit.occurredOn = TestClock.day0
    edit.budget.override = nil
    #expect(await edit.save() == id)
    #expect(try await MoneyFixture.expenseEntries(context).first?.record.budget == nil)
    #expect(try await MoneyFixture.changeRecords(context).last?.changes == [.budget(from: MoneyFixture.main, to: nil)])
  }

  @Test("should refuse an override whose budget was deleted while the form was open, then fall back to the rule")
  func refusesADeletedBudget() async throws {
    let context = try await MoneyFixture.context()
    let trip = try await BudgetFixture.create(context, BudgetFixture.trip("Lisbon", from: 0, through: 4))
    let form = ExpenseForm(mode: .create, options: try await MoneyFixture.options(context), context: context, locale: BudgetFixture.english)
    form.amountText = "12"
    form.budget.override = trip
    try await context.writer.write { _, transaction in try BudgetEdits.delete(trip, today: TestClock.day0, in: &transaction) }

    #expect(await form.save() == nil)
    #expect(form.failure?.headline == WritingErrors.presented(FinanceError.budgetAbsent(trip))?.headline)
    #expect(try await MoneyFixture.expenseEntries(context).isEmpty)
    #expect(form.budget.override == nil)
    #expect(form.budget.choices(currency: MoneyFixture.euro, on: TestClock.day0).map(\.id) == [MoneyFixture.main])
    #expect(await form.save() != nil)
  }

  @Test("should leave an override naming a deleted budget as it was when the owner does not touch the chip")
  func keepsAnUntouchedDeadOverride() async throws {
    let context = try await MoneyFixture.context()
    let trip = try await BudgetFixture.create(context, BudgetFixture.trip("Lisbon", from: 0, through: 4))
    let expense = ExpenseRecord(
      id: UUID.v7(at: context.clock.now()), amountMinor: 500, currency: MoneyFixture.euro, occurredOn: TestClock.day0, category: MoneyFixture.food, budget: trip,
      loggedAtMillis: AccrueClock.millis(context.clock.now()))
    try await context.writer.write { moment, transaction in
      _ = try ExpenseEdits.create(expense, today: moment.today, in: &transaction)
      try BudgetEdits.delete(trip, today: TestClock.day0, in: &transaction)
    }
    let form = ExpenseForm(mode: .edit(expense), options: try await MoneyFixture.options(context), context: context, locale: BudgetFixture.english)
    #expect(form.budget.override == nil)
    #expect(!form.hasChanges)
    form.note = "Snack"
    #expect(await form.save() == expense.id)
    #expect(try await MoneyFixture.expenseEntries(context).first?.record.budget == trip)
  }

  @Test("should give a subscription an override every cycle counts in, and keep a cycle expense's prefill from it")
  func overridesASubscription() async throws {
    let context = try await MoneyFixture.context()
    let trip = try await BudgetFixture.create(context, BudgetFixture.trip("Lisbon", from: 0, through: 4))
    let form = SubscriptionForm(options: try await MoneyFixture.options(context), context: context, locale: BudgetFixture.english)
    form.name = "Music"
    form.amountText = "11.99"
    form.budget.override = trip
    let id = try #require(await form.save())
    #expect(try await MoneyFixture.subscriptions(context).first?.record.budget == trip)

    let edit = try #require(try await SubscriptionForm.load(id, context: context, locale: BudgetFixture.english))
    #expect(edit.budget.override == trip && !edit.hasChanges)
    edit.budget.override = nil
    #expect(await edit.save() == id)
    #expect(try await MoneyFixture.subscriptions(context).first?.record.budget == nil)

    let again = try #require(try await SubscriptionForm.load(id, context: context, locale: BudgetFixture.english))
    again.budget.override = trip
    #expect(await again.save() == id)
    let confirmation = CycleConfirmation(subscription: id, billingDate: TestClock.day0)
    try await context.writer.write { moment, transaction in _ = try SubscriptionCycles.confirm(confirmation, loggedAtMillis: moment.instantMillis, in: &transaction) }
    let cycle = try #require(try await MoneyFixture.expenseEntries(context).first?.record)
    let cycleForm = ExpenseForm(mode: .edit(cycle), options: try await MoneyFixture.options(context), context: context, locale: BudgetFixture.english)
    #expect(cycleForm.subscriptionOverride == trip)
    #expect(cycleForm.budget.spending == .subscriptionCharge(override: trip))
    let assignment = cycleForm.budget.assignment(currency: cycle.currency, on: cycle.occurredOn)
    #expect(assignment == BudgetAssignment(budget: trip, reason: .subscriptionOverride))
  }

  @Test("should keep a subscription's charges out of a trip in their currency unless the owner moves one there")
  func keepsChargesOutOfTrips() async throws {
    let context = try await MoneyFixture.context()
    let trip = try await BudgetFixture.create(context, BudgetFixture.trip("Lisbon", from: 0, through: 4))
    let form = SubscriptionForm(options: try await MoneyFixture.options(context), context: context, locale: BudgetFixture.english)
    #expect(form.budget.automatic(currency: MoneyFixture.euro, on: TestClock.day0) == BudgetAssignment(budget: MoneyFixture.main, reason: .monthly))
    #expect(
      form.budget.explanation(currency: MoneyFixture.euro, on: TestClock.day0, locale: BudgetFixture.english)
        == "It’s the monthly budget for EUR.")
    form.name = "Music"
    form.amountText = "11.99"
    let id = try #require(await form.save())
    let confirmation = CycleConfirmation(subscription: id, billingDate: TestClock.day0)
    try await context.writer.write { moment, transaction in _ = try SubscriptionCycles.confirm(confirmation, loggedAtMillis: moment.instantMillis, in: &transaction) }
    let cycle = try #require(try await MoneyFixture.expenseEntries(context).first?.record)
    let cycleForm = ExpenseForm(mode: .edit(cycle), options: try await MoneyFixture.options(context), context: context, locale: BudgetFixture.english)
    #expect(cycleForm.assignedBudget?.id == MoneyFixture.main)
    cycleForm.budget.override = trip
    #expect(cycleForm.assignedBudget?.id == trip, "an override still moves a charge into the trip")

    let logged = ExpenseForm(mode: .create, options: try await MoneyFixture.options(context), context: context, locale: BudgetFixture.english)
    #expect(logged.assignedBudget?.id == trip)
  }

  @Test("should name the budgets an expense moved between in its history")
  func namesTheBudgetInHistory() async throws {
    let context = try await MoneyFixture.context()
    let trip = try await BudgetFixture.create(context, BudgetFixture.trip("Lisbon", from: 0, through: 4))
    let expense = try await MoneyFixture.expense(context, 1_000)
    let form = ExpenseForm(mode: .edit(expense), options: try await MoneyFixture.options(context), context: context, locale: BudgetFixture.english)
    form.budget.override = trip
    #expect(await form.save() == expense.id)
    let back = ExpenseForm(
      mode: .edit(try #require(try await MoneyFixture.expenseEntries(context).first?.record)), options: try await MoneyFixture.options(context), context: context,
      locale: BudgetFixture.english)
    back.budget.override = MoneyFixture.main
    #expect(await back.save() == expense.id)

    let detail = ExpenseDetailModel(id: expense.id, context: context)
    let running = Task { await detail.run() }
    defer { running.cancel() }
    try await TestClock.until("the detail") { detail.expense?.budget == MoneyFixture.main && detail.budgets.state.value?.isEmpty == false }
    let lines = detail.historyLines(locale: BudgetFixture.english).map(\.text)
    #expect(lines.contains("Budget added: Lisbon"))
    #expect(lines.contains("Budget Lisbon → \(BudgetCopy.monthlyName(MoneyFixture.euro))"))
    #expect(detail.budgetName(UUID()) == "A budget not on this device")
  }
}
