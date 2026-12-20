import Foundation
import ShadowCore
import ShadowStore
import Synchronization
import Testing

@testable import AccrueCore

@Suite("Shadow Accrue reminder reads", TestTimeLimit.quick)
struct ReminderReadsTests {
  private static let day = MoneyReadsFixture.date("2026-03-02")

  private static func day(_ offset: Int) -> LocalDate {
    guard let day = day.adding(days: offset) else { preconditionFailure("\(offset) days on is a date") }
    return day
  }

  private static func date(_ offset: Int, hour: Int) -> Date {
    Date(timeIntervalSince1970: TimeInterval(MoneyReadsFixture.millis(day(offset), hour: hour)) / 1000)
  }

  private static func query() throws -> ReminderQuery {
    try ReminderQuery(limit: ReminderQuery.systemPendingLimit, device: .gmt)
  }

  private static func subscription(
    _ number: Int, _ name: String, due offset: Int = 3, enabled: Bool = true, lead: StoredChoice<SubscriptionReminderLead> = .known(.oneDay), active: Bool = true
  ) -> SubscriptionRecord {
    SubscriptionRecord(
      id: MoneyReadsFixture.id(number), name: name, note: "private words", amountMinor: 1_299, currency: MoneyReadsFixture.currency("EUR"), frequency: .known(.monthly),
      billingDay: 5, anchorOn: day(offset), category: MoneyReadsFixture.category("subs"), reminderEnabled: enabled, reminderLead: lead, active: active)
  }

  private static func seeded(_ records: [any AccrueRecord]) async throws -> VaultStore {
    let store = try AccrueStore.openInMemory()
    try await MoneyReadsFixture.seed(store, [AccountSettingsRecord(), MoneyReadsFixture.main()] + records)
    return store
  }

  private static func confirm(_ number: Int, due offset: Int = 3, at date: Date, in store: VaultStore) async throws {
    let cycle = CycleConfirmation(subscription: MoneyReadsFixture.id(number), billingDate: day(offset))
    let confirmed = try await store.write { transaction in
      try SubscriptionCycles.confirm(cycle, loggedAtMillis: Int64(date.timeIntervalSince1970 * 1000), in: &transaction)
    }
    #expect(confirmed != nil)
  }

  @Test func shouldRemindOnlyTheActiveSubscriptionsThatAskForIt() async throws {
    let removed = Self.subscription(5, "Gone")
    let store = try await Self.seeded([
      Self.subscription(1, "Music"), Self.subscription(2, "Paused", active: false), Self.subscription(3, "Newer", lead: .unknown("2_weeks")),
      Self.subscription(4, "Quiet", enabled: false), removed,
    ])
    _ = try await store.write { transaction in try SubscriptionRecord.remove(removed.ref, in: &transaction) }

    let plan = try await ReminderReads.plan(in: store, query: try Self.query(), now: Self.date(0, hour: 10))
    #expect(plan.reminders.map(\.fireAt) == [Self.date(2, hour: 9)], "09:00 the day before the charge")
    #expect(
      plan.reminders.map(\.content) == [
        SubscriptionReminder(
          subscription: MoneyReadsFixture.id(1), name: "Music", dueOn: Self.day(3), amount: MoneyAmount(amountMinor: 1_299, currency: MoneyReadsFixture.currency("EUR")),
          lead: .oneDay)
      ])
    #expect(!String(reflecting: plan).contains("private words"), "a subscription's note never reaches a notification")
  }

  @Test func shouldSettleAConfirmedCycleForTwoDaysAndRemindTheNextOne() async throws {
    let store = try await Self.seeded([Self.subscription(1, "Music")])
    try await Self.confirm(1, at: Self.date(0, hour: 11), in: store)
    let occurrence = ReminderOccurrence(subscription: MoneyReadsFixture.id(1), dueOn: Self.day(3))

    let confirmed = try await ReminderReads.plan(in: store, query: try Self.query(), now: Self.date(0, hour: 12))
    #expect(confirmed.reminders.isEmpty, "the next cycle is a month away")
    #expect(confirmed.settled == [occurrence])
    #expect(try await ReminderReads.plan(in: store, query: try Self.query(), now: Self.date(1, hour: 23)).settled == [occurrence])
    #expect(try await ReminderReads.plan(in: store, query: try Self.query(), now: Self.date(2, hour: 0)).settled.isEmpty)
    let next = try await ReminderReads.plan(in: store, query: try Self.query(), now: Self.date(30, hour: 0))
    #expect(next.reminders.map(\.content.dueOn) == [MoneyReadsFixture.date("2026-04-05")])
  }

  @Test func shouldKeepACycleConfirmedWhenItsExpenseIsDeleted() async throws {
    let store = try await Self.seeded([Self.subscription(1, "Music")])
    try await Self.confirm(1, at: Self.date(0, hour: 11), in: store)
    let id = SubscriptionCycles.expenseID(for: CycleConfirmation(subscription: MoneyReadsFixture.id(1), billingDate: Self.day(3)))
    _ = try await store.write { transaction in try ExpenseEdits.delete(id, in: &transaction) }
    #expect(try await ReminderReads.plan(in: store, query: try Self.query(), now: Self.date(0, hour: 12)).reminders.isEmpty)
  }

  @Test func shouldMoveTheRemindersWhenTheAccountsZoneChanges() async throws {
    let store = try await Self.seeded([Self.subscription(1, "Music")])
    _ = try await store.write { transaction in try AccountSettingsRecord.edit(AccrueKey.accountSettings.ref, in: &transaction) { $0.timeZone = "Asia/Tokyo" } }
    let plan = try await ReminderReads.plan(in: store, query: try Self.query(), now: Self.date(0, hour: 10))
    #expect(plan.reminders.map(\.fireAt) == [Self.date(2, hour: 0)], "09:00 in Tokyo is midnight UTC")
  }

  @Test func shouldGiveTheSameIdentifiersOnEveryDevice() async throws {
    let records = [Self.subscription(1, "Music"), Self.subscription(2, "Films", due: 4)]
    let now = Self.date(0, hour: 10)
    let first = try await ReminderReads.plan(in: try await Self.seeded(records), query: try Self.query(), now: now)
    let second = try await ReminderReads.plan(in: try await Self.seeded(records.reversed()), query: try Self.query(), now: now)
    #expect(first.reminders.count == 2 && first.reminders == second.reminders)
  }

  @Test func shouldKeepTheOtherRemindersWhenTheSettingsAndASubscriptionCannotBeRead() async throws {
    let store = try AccrueStore.openInMemory()
    try await MoneyReadsFixture.seed(store, [Self.subscription(1, "Music")])
    _ = try await store.write { transaction in
      try transaction.set(AccrueKey.accountSettings.ref, ["natural_key": AccrueKey.accountSettings.stored, "time_zone": 7])
      try transaction.set(SubscriptionRecord.ref(MoneyReadsFixture.id(9)), ["name": 7, "reminder_enabled": true])
    }
    let plan = try await ReminderReads.plan(in: store, query: try Self.query(), now: Self.date(0, hour: 10))
    #expect(plan.reminders.map(\.fireAt) == [Self.date(2, hour: 9)])
  }

  @Test func shouldStopWaitingWhenTheObservationIsCancelled() async throws {
    let store = try await Self.seeded([Self.subscription(1, "Music")])
    let cancelled = Mutex(false)
    let plans = ReminderReads.observePlan(
      in: store, query: try Self.query(), now: { Self.date(0, hour: 5) },
      waitUntil: { _ in
        do {
          try await Task.sleep(for: .seconds(3_600))
        } catch {
          cancelled.withLock { $0 = true }
          throw error
        }
      })
    let (started, signal) = AsyncStream<Void>.makeStream()
    let consumer = Task {
      var iterator = plans.makeAsyncIterator()
      _ = try await iterator.next()
      signal.yield()
      _ = try await iterator.next()
    }
    var startedIterator = started.makeAsyncIterator()
    _ = await startedIterator.next()
    try await Task.sleep(for: .milliseconds(50))
    consumer.cancel()
    for _ in 0..<400 where !cancelled.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(5)) }
    #expect(cancelled.withLock { $0 }, "the pending wait for the next change is cancelled with the stream")
  }

  @Test func shouldReEmitAfterAConfirmationAndWhenAReminderFires() async throws {
    let store = try await Self.seeded([Self.subscription(1, "Music", due: 1), Self.subscription(2, "Films", due: 1)])
    let now = Mutex(Self.date(0, hour: 5))
    let waits = Mutex<[Date]>([])
    let armed = Mutex(false)
    let plans = ReminderReads.observePlan(
      in: store, query: try Self.query(), now: { now.withLock { $0 } },
      waitUntil: { until in
        waits.withLock { $0.append(until) }
        while !armed.withLock({ armed in
          defer { armed = false }
          return armed
        }) { try await Task.sleep(for: .milliseconds(5)) }
        now.withLock { $0 = until }
      })
    var iterator = plans.makeAsyncIterator()

    let first = try #require(try await iterator.next())
    #expect(first.reminders.count == 2 && first.changesAt == Self.date(0, hour: 9))
    try await Self.confirm(1, due: 1, at: Self.date(0, hour: 5), in: store)
    let confirmed = try #require(try await iterator.next())
    #expect(confirmed.reminders.map(\.content.name) == ["Films"] && confirmed.settled.count == 1)

    armed.withLock { $0 = true }
    let fired = try #require(try await iterator.next())
    #expect(fired.reminders.isEmpty && fired.changesAt == Self.date(1, hour: 0), "the reminder fired; the next change is midnight")
    #expect(waits.withLock { $0.first } == Self.date(0, hour: 9))
  }
}
