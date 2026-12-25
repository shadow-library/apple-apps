import AccrueCore
import Foundation
import ShadowAppShell
import ShadowStore
import Testing

@testable import Accrue

@MainActor
@Suite("Subscriptions", TestTimeLimit.standard)
struct SubscriptionsModelTests {
  private static func music(_ context: AccrueScreenContext, due: LocalDate = TestClock.day0) async throws -> UUID {
    let form = SubscriptionForm(options: try await MoneyFixture.options(context), context: context, locale: MoneyFixture.english)
    form.name = " Music "
    form.amountText = "11.99"
    form.nextDue = due
    return try #require(await form.save())
  }

  @Test("should create a subscription with the billing day of its due date")
  func createsASubscription() async throws {
    let context = try await MoneyFixture.context()
    let id = try await Self.music(context, due: TestClock.day(30))

    let record = try #require(try await MoneyFixture.subscriptions(context).first?.record)
    #expect(record.id == id)
    #expect(record.name == "Music")
    #expect(record.amountMinor == 1199)
    #expect(record.currency == MoneyFixture.euro)
    #expect(record.frequency == .known(.monthly))
    #expect(record.anchorOn == TestClock.day(30))
    #expect(record.billingDay == TestClock.day(30).day)
    #expect(record.category == MoneyFixture.subs)
    #expect(record.reminderEnabled && record.reminderLead == .known(.oneDay))
  }

  @Test("should offer a subscription only the currencies with a monthly budget, a trip's never")
  func offersMonthlyCurrencies() async throws {
    let context = try await MoneyFixture.context(budgets: [MoneyFixture.krone])
    _ = try await BudgetFixture.create(context, BudgetFixture.trip("Lisbon", from: 0, through: 4))
    let options = try await MoneyFixture.options(context)

    #expect(options.monthlyCurrencies(including: nil) == [MoneyFixture.krone])
    #expect(options.currencies(on: TestClock.day0, including: nil) == [MoneyFixture.krone, MoneyFixture.euro], "an expense can be in the trip's too")
    let form = SubscriptionForm(options: options, context: context, locale: MoneyFixture.english)
    #expect(form.currency == MoneyFixture.krone)
  }

  @Test("should total the active subscriptions apart in each currency")
  func totalsEachCurrency() async throws {
    let context = try await MoneyFixture.context()
    _ = try await Self.music(context)
    let cloud = SubscriptionForm(options: try await MoneyFixture.options(context), context: context, locale: MoneyFixture.english)
    cloud.name = "Cloud"
    cloud.currency = MoneyFixture.krone
    cloud.amountText = "99"
    #expect(await cloud.save() != nil)
    let model = SubscriptionsModel(context: context)
    let running = Task { await model.run() }
    defer { running.cancel() }

    let overview = try await MoneyFixture.loaded(model.overview, "both subscriptions") { $0.items.count == 2 }
    let monthly = Dictionary(uniqueKeysWithValues: overview.totals.map { ($0.currency, $0.monthlyMinor) })
    #expect(monthly == [MoneyFixture.euro: 1199, MoneyFixture.krone: 9900])
  }

  @Test("should refuse a blank name and a due date before today")
  func refusesABlankName() async throws {
    let context = try await MoneyFixture.context()
    let form = SubscriptionForm(options: try await MoneyFixture.options(context), context: context, locale: MoneyFixture.english)
    form.name = "   "
    form.amountText = "5"
    #expect(form.nameIssue != nil)
    #expect(!form.canSave)
    form.name = "Gym"
    form.nextDue = TestClock.day(-1)
    #expect(!form.canSave)
    #expect(await form.save() == nil)
    #expect(try await MoneyFixture.subscriptions(context).isEmpty)
  }

  @Test("should confirm a due cycle once, writing its expense under the derived id, and move the next due date")
  func confirmsACycle() async throws {
    let context = try await MoneyFixture.context()
    let id = try await Self.music(context)
    let model = SubscriptionsModel(context: context)
    let running = Task { await model.run() }
    defer { running.cancel() }

    let overview = try await MoneyFixture.loaded(model.overview, "the subscription") { $0.items.count == 1 }
    let standing = try #require(overview.items.first)
    #expect(standing.dueState == .due)

    await model.confirm(standing, locale: MoneyFixture.english)
    #expect(model.failure == nil)
    #expect(model.notice?.contains("Music") == true)
    let confirmation = CycleConfirmation(subscription: id, billingDate: TestClock.day0)
    let expenses = try await MoneyFixture.expenseEntries(context).map(\.record)
    #expect(expenses.map(\.id) == [SubscriptionCycles.expenseID(for: confirmation)])
    #expect(expenses.first?.amountMinor == 1199)
    #expect(expenses.first?.occurredOn == TestClock.day0 && expenses.first?.category == MoneyFixture.subs)

    let moved = try await MoneyFixture.loaded(model.overview, "the next cycle") { $0.items.first?.nextDue == LocalDate(isoString: "2026-04-02") }
    #expect(moved.items.first?.dueState == SubscriptionDueState.none)

    await model.confirm(standing, locale: MoneyFixture.english)
    #expect(model.notice == String(localized: "Already confirmed for this cycle.", table: "Money"))
    #expect(try await MoneyFixture.expenseEntries(context).count == 1)
  }

  @Test("should take a confirmed charge back, making its cycle due again")
  func takesACharge() async throws {
    let context = try await MoneyFixture.context()
    _ = try await Self.music(context)
    let model = SubscriptionsModel(context: context)
    let running = Task { await model.run() }
    defer { running.cancel() }
    let due = try #require(try await MoneyFixture.loaded(model.overview, "the subscription") { $0.items.count == 1 }.items.first)

    await model.confirm(due, locale: MoneyFixture.english)
    #expect(model.canTakeBack)
    await model.takeBack()

    #expect(model.failure == nil && !model.canTakeBack)
    _ = try await MoneyFixture.loaded(model.overview, "the cycle due again") { $0.items.first?.nextDue == TestClock.day0 }
    #expect(try await MoneyFixture.liveExpenses(context).isEmpty)
  }

  @Test("should pause and resume a subscription")
  func pausesAndResumes() async throws {
    let context = try await MoneyFixture.context()
    let id = try await Self.music(context)
    let model = SubscriptionsModel(context: context)

    await model.setActive(id, false)
    #expect(try await MoneyFixture.subscriptions(context).first?.record.active == false)
    #expect(model.notice == String(localized: "Subscription paused.", table: "Money"))
    await model.setActive(id, true)
    #expect(try await MoneyFixture.subscriptions(context).first?.record.active == true)
  }

  @Test("should list as awaiting confirmation only active subscriptions due today or before")
  func awaitsConfirmation() async throws {
    let context = try await MoneyFixture.context()
    func subscription(_ name: String, due: LocalDate, active: Bool = true) -> SubscriptionRecord {
      SubscriptionRecord(
        id: UUID(), name: name, amountMinor: 1199, currency: MoneyFixture.euro, frequency: .known(.monthly), billingDay: due.day, anchorOn: due, category: MoneyFixture.subs,
        active: active)
    }
    let overdue = subscription("Overdue", due: TestClock.day(-2))
    let due = subscription("Due", due: TestClock.day0)
    let records = [overdue, due, subscription("Later", due: TestClock.day(5)), subscription("Paused", due: TestClock.day0, active: false)]
    try await context.writer.write { _, transaction in
      for record in records { _ = try record.create(in: &transaction) }
    }
    let model = SubscriptionsModel(context: context)
    let running = Task { await model.run() }
    defer { running.cancel() }

    let overview = try await MoneyFixture.loaded(model.overview, "the four subscriptions") { $0.items.count == 4 }
    #expect(Set(overview.awaitingConfirmation.map(\.subscription.name)) == ["Overdue", "Due"])

    let standing = try #require(overview.awaitingConfirmation.first { $0.subscription.id == due.id })
    await model.confirm(standing, locale: MoneyFixture.english)
    let after = try await MoneyFixture.loaded(model.overview, "the confirmed one gone") { $0.awaitingConfirmation.count == 1 }
    #expect(after.awaitingConfirmation.map(\.subscription.id) == [overdue.id])
  }

  @Test("should open an edit on the next due date after a confirmed cycle and keep it after that cycle")
  func editsAfterAConfirmation() async throws {
    let context = try await MoneyFixture.context()
    let id = try await Self.music(context)
    let confirmation = CycleConfirmation(subscription: id, billingDate: TestClock.day0)
    _ = try await context.writer.write { moment, transaction in try SubscriptionCycles.confirm(confirmation, loggedAtMillis: moment.instantMillis, in: &transaction) }

    let form = try #require(try await SubscriptionForm.load(id, context: context, locale: MoneyFixture.english))
    let april = try #require(LocalDate(isoString: "2026-04-02"))
    #expect(form.nextDue == april, "the derived next due date, not the anchor")
    #expect(form.earliestDue == TestClock.day(1))
    #expect(!form.hasChanges)
    form.nextDue = TestClock.day0
    #expect(form.dueIssue != nil)
    #expect(!form.canSave)

    let may = try #require(LocalDate(isoString: "2026-05-02"))
    form.nextDue = may
    #expect(form.dueIssue == nil)
    #expect(await form.save() == id)
    let record = try #require(try await MoneyFixture.subscriptions(context).first?.record)
    #expect(record.anchorOn == may && record.billingDay == 2)
    let model = SubscriptionsModel(context: context)
    let running = Task { await model.run() }
    defer { running.cancel() }
    _ = try await MoneyFixture.loaded(model.overview, "the moved due date") { $0.items.first?.nextDue == may }
  }

  @Test("should write only the fields the form moved, keeping a pause and a note made while it was open")
  func keepsConcurrentChanges() async throws {
    let context = try await MoneyFixture.context()
    let id = try await Self.music(context)
    let form = try #require(try await SubscriptionForm.load(id, context: context, locale: MoneyFixture.english))
    _ = try await context.writer.write { moment, transaction in
      try SubscriptionEdits.update(id, in: &transaction) { subscription in
        subscription.active = false
        subscription.note = "Family plan"
      }
    }

    form.amountText = "12.99"
    #expect(await form.save() == id)

    let record = try #require(try await MoneyFixture.subscriptions(context).first?.record)
    #expect(record.amountMinor == 1299)
    #expect(!record.active)
    #expect(record.note == "Family plan")
    #expect(record.name == "Music")
  }

  @Test("should edit and delete a subscription, and refuse one that is gone")
  func editsAndDeletes() async throws {
    let context = try await MoneyFixture.context()
    let id = try await Self.music(context)
    let record = try #require(try await MoneyFixture.subscriptions(context).first?.record)
    let form = SubscriptionForm(editing: record, options: try await MoneyFixture.options(context), context: context, locale: MoneyFixture.english)
    #expect(form.amountText == "11.99")
    #expect(!form.canSave)
    form.frequency = .custom
    form.customIntervalDays = 14
    #expect(await form.save() == id)
    let edited = try #require(try await MoneyFixture.subscriptions(context).first?.record)
    #expect(edited.frequency == .known(.custom) && edited.customIntervalDays == 14)

    _ = try await context.writer.write { moment, transaction in
      try SubscriptionEdits.update(id, in: &transaction) { $0.note = "Family plan" }
    }
    #expect(await form.delete())
    let removed = try #require(try await MoneyFixture.subscriptions(context).first)
    #expect(removed.isRemoved)
    #expect(removed.record.note == nil, "the owner's words go with it")

    let model = SubscriptionsModel(context: context)
    await model.setActive(id, false)
    #expect(model.failure?.headline == String(localized: "That subscription no longer exists.", table: "Writing"))
  }
}

@MainActor
@Suite("CategoriesModel", TestTimeLimit.standard)
struct CategoriesModelTests {
  private static func records(_ context: AccrueScreenContext) async throws -> [ExpenseCategoryRecord] {
    try await context.store.read { transaction in try ExpenseCategoryRecord.listing(in: transaction).entries.map(\.record) }
  }

  @Test("should archive a category through its record, hide it from new entries, and restore it")
  func archivesAndRestores() async throws {
    let context = try await MoneyFixture.context()
    let model = CategoriesModel(context: context)
    let running = Task { await model.run() }
    defer { running.cancel() }
    _ = try await MoneyFixture.loaded(model.overview, "the categories")

    await model.setArchived(MoneyFixture.transport, true)
    #expect(model.failure == nil)
    let archived = try await MoneyFixture.loaded(model.overview, "the archived category") { snapshot in
      snapshot.overview.categories.first { $0.key == MoneyFixture.transport }?.isArchived == true
    }
    #expect(archived.overview.thisMonth.isEmpty, "nothing was spent this month")
    let options = try await MoneyFixture.options(context)
    #expect(!options.categories(including: nil).contains { $0.key == MoneyFixture.transport })
    #expect(options.categories(including: MoneyFixture.transport).contains { $0.key == MoneyFixture.transport }, "an expense already filed there keeps it")

    await model.setArchived(MoneyFixture.transport, false)
    _ = try await MoneyFixture.loaded(model.overview, "the restored category") { snapshot in
      snapshot.overview.categories.first { $0.key == MoneyFixture.transport }?.isArchived == false
    }
    let records = try await Self.records(context)
    #expect(records.map(\.categoryKey) == [MoneyFixture.transport] && records.first?.archived == false)
  }

  @Test("should count a category's expenses across currencies and total it apart in each it was spent in")
  func totalsPerCurrency() async throws {
    let context = try await MoneyFixture.context()
    try await MoneyFixture.expense(context, 1_200)
    try await MoneyFixture.expense(context, 800)
    try await MoneyFixture.expense(context, 29_900, MoneyFixture.krone)
    try await MoneyFixture.expense(context, 500, category: MoneyFixture.transport)
    let model = CategoriesModel(context: context)
    let running = Task { await model.run() }
    defer { running.cancel() }
    _ = try await MoneyFixture.loaded(model.overview, "the categories")

    #expect(model.count(of: MoneyFixture.food) == 3)
    let english = MoneyFixture.english
    let food = [MoneyText.formatted(2_000, MoneyFixture.euro, locale: english), MoneyText.formatted(29_900, MoneyFixture.krone, locale: english)]
    #expect(Set(model.amounts(of: MoneyFixture.food, locale: english)) == Set(food))
    #expect(model.amounts(of: MoneyFixture.transport, locale: english) == ["€5.00"])
    #expect(model.count(of: MoneyFixture.subs) == 0 && model.amounts(of: MoneyFixture.subs, locale: english).isEmpty)
  }

  @Test("should refuse to archive uncategorised, writing nothing")
  func refusesPermanentCategories() async throws {
    let context = try await MoneyFixture.context()
    let model = CategoriesModel(context: context)

    await model.setArchived(MoneyFixture.uncategorised, true)

    #expect(model.failure?.headline == String(localized: "Uncategorized and Subscriptions are always kept, so they can’t be archived.", table: "Writing"))
    #expect(try await Self.records(context).isEmpty)
  }

  @Test("should add and rename a category, refusing a name another live category shows, whatever its accents or case")
  func namesCategories() async throws {
    let context = try await MoneyFixture.context()
    let model = CategoriesModel(context: context)
    let running = Task { await model.run() }
    defer { running.cancel() }
    _ = try await MoneyFixture.loaded(model.overview, "the categories")

    await model.save("Café", for: .add)
    #expect(model.failure == nil)
    let added = try await MoneyFixture.loaded(model.overview, "the new one") { $0.overview.categories.contains { $0.label == "Café" } }
    let key = try #require(added.overview.categories.first { $0.label == "Café" }?.key)

    await model.save(" cafe ", for: .add)
    #expect(model.failure?.headline == String(localized: "There’s already a category with that name.", table: "Writing"))
    await model.save("Coffee", for: .rename(key, from: "Café"))
    _ = try await MoneyFixture.loaded(model.overview, "the new name") { $0.overview.categories.contains { $0.key == key && $0.label == "Coffee" } }
  }
}
