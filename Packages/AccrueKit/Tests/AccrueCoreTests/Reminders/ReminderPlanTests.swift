import Foundation
import ShadowCore
import Testing

@testable import AccrueCore

@Suite("Shadow Accrue reminder plan", TestTimeLimit.quick)
struct ReminderPlanTests {
  private static let berlin = TimeZone(identifier: "Europe/Berlin")!
  private static let eur = MoneyReadsFixture.currency("EUR")

  private static func instant(_ text: String) -> Date {
    guard let date = ISO8601DateFormatter().date(from: text) else { preconditionFailure("\(text) is an instant") }
    return date
  }

  private static func millis(_ text: String) -> Int64 {
    Int64(instant(text).timeIntervalSince1970 * 1000)
  }

  private static func reminder(
    _ number: Int = 1, name: String = "Music", amountMinor: Int64 = 1_299, due: String, lead: SubscriptionReminderLead = .onDay
  ) -> SubscriptionReminder {
    SubscriptionReminder(
      subscription: MoneyReadsFixture.id(number), name: name, dueOn: MoneyReadsFixture.date(due), amount: MoneyAmount(amountMinor: amountMinor, currency: eur), lead: lead)
  }

  private static func plan(
    _ reminders: [SubscriptionReminder] = [], confirmed: [(due: String, at: String)] = [], zone: String? = "Europe/Berlin", days: Int = 7,
    limit: Int = ReminderQuery.systemPendingLimit, device: TimeZone = berlin, now: String
  ) throws -> ReminderPlan {
    let sources = ReminderSources(
      zone: AccountZone(identifier: zone), reminders: reminders,
      confirmed: confirmed.map { ReminderSources.Confirmed(occurrence: occurrence(due: $0.due), atMillis: millis($0.at)) })
    return ReminderPlan.make(sources, query: try ReminderQuery(horizonDays: days, limit: limit, device: device), now: instant(now))
  }

  private static func occurrence(due: String) -> ReminderOccurrence {
    ReminderOccurrence(subscription: MoneyReadsFixture.id(1), dueOn: MoneyReadsFixture.date(due))
  }

  private static func fires(_ plan: ReminderPlan) -> [Int64] {
    plan.reminders.map(\.fireAtMillis)
  }

  @Test func shouldFireAtNineInTheAccountsZoneOnTheDayTheLeadNames() throws {
    let plan = try Self.plan(
      [Self.reminder(1, due: "2026-11-20", lead: .threeDays), Self.reminder(2, due: "2026-11-18"), Self.reminder(3, due: "2026-11-20", lead: .oneDay)],
      now: "2026-11-16T05:00:00Z")
    #expect(
      Self.fires(plan) == [Self.millis("2026-11-17T08:00:00Z"), Self.millis("2026-11-18T08:00:00Z"), Self.millis("2026-11-19T08:00:00Z")], "09:00 in Berlin each day")
    #expect(plan.reminders.map(\.content.subscription) == [1, 2, 3].map(MoneyReadsFixture.id))
    #expect(plan.reminders.allSatisfy { $0.identifier.hasPrefix(Reminder.identifierPrefix) })
    let late = try Self.plan([Self.reminder(due: "2026-11-20", lead: .threeDays)], now: "2026-11-18T05:00:00Z")
    #expect(late.reminders.isEmpty, "the reminder day has passed though the charge has not")
  }

  @Test func shouldLeaveOutAFireInstantThatHasPassedOrLiesBeyondTheWindow() throws {
    let due = [Self.reminder(due: "2026-11-17")]
    #expect(try Self.plan(due, now: "2026-11-17T08:00:00Z").reminders.isEmpty, "a reminder firing now has fired")
    #expect(try Self.plan(due, now: "2026-11-17T07:59:59Z").reminders.count == 1)
    #expect(try Self.plan(due, days: 1, now: "2026-11-16T08:00:00Z").reminders.count == 1, "exactly a day away is within the window")
    #expect(try Self.plan(due, days: 1, now: "2026-11-16T07:59:59Z").reminders.isEmpty)
  }

  @Test func shouldKeepNineOClockAcrossTheClockChanges() throws {
    let spring = try Self.plan([Self.reminder(1, due: "2026-03-28"), Self.reminder(2, due: "2026-03-29")], days: 2, now: "2026-03-28T00:00:00Z")
    #expect(Self.fires(spring) == [Self.millis("2026-03-28T08:00:00Z"), Self.millis("2026-03-29T07:00:00Z")], "09:00 CET, then 09:00 CEST")
    let autumn = try Self.plan([Self.reminder(1, due: "2026-10-24"), Self.reminder(2, due: "2026-10-25")], days: 2, now: "2026-10-24T05:00:00Z")
    #expect(Self.fires(autumn) == [Self.millis("2026-10-24T07:00:00Z"), Self.millis("2026-10-25T08:00:00Z")], "09:00 CEST, then 09:00 CET")
  }

  @Test func shouldFollowTheAccountsZoneElseTheDevices() throws {
    let due = [Self.reminder(due: "2026-11-17")]
    let now = "2026-11-16T05:00:00Z"
    #expect(Self.fires(try Self.plan(due, zone: "America/New_York", now: now)) == [Self.millis("2026-11-17T14:00:00Z")])
    #expect(Self.fires(try Self.plan(due, zone: nil, device: .gmt, now: now)) == [Self.millis("2026-11-17T09:00:00Z")], "the device's zone before the account has one")
    #expect(Self.fires(try Self.plan(due, zone: "Mars/Olympus_Mons", now: now)) == [Self.millis("2026-11-17T08:00:00Z")], "nor a zone this device knows")
  }

  @Test func shouldSkipToTheTransitionWhenTheZoneHasNoNineOClockThatDay() throws {
    let samoa = try Self.plan([Self.reminder(due: "2011-12-30")], zone: "Pacific/Apia", now: "2011-12-29T00:00:00Z")
    #expect(Self.fires(samoa) == [Self.millis("2011-12-30T10:00:00Z")], "Samoa had no 30 December 2011: midnight of the 31st, when the gap ended")
  }

  @Test func shouldChangeAtTheSoonestOfTheNextFireAnEntryIntoTheWindowAndMidnight() throws {
    let firing = try Self.plan([Self.reminder(due: "2026-11-16")], now: "2026-11-16T06:00:00Z")
    #expect(firing.changesAt == Self.instant("2026-11-16T08:00:00Z"))
    let entering = try Self.plan([Self.reminder(due: "2026-10-25")], days: 1, now: "2026-10-24T07:30:00Z")
    #expect(entering.reminders.isEmpty && entering.changesAt == Self.instant("2026-10-24T08:00:00Z"), "when 09:00 CET on the 25th comes within a day")
    #expect(Self.fires(try Self.plan([Self.reminder(due: "2026-10-25")], days: 1, now: "2026-10-24T08:00:00Z")) == [Self.millis("2026-10-25T08:00:00Z")])
    #expect(try Self.plan(now: "2026-11-16T12:00:00Z").changesAt == Self.instant("2026-11-16T23:00:00Z"), "midnight in Berlin")
  }

  @Test func shouldKeepTheSoonestUpToTheLimitAndCountTheRest() throws {
    let due = (1...6).map { Self.reminder($0, name: "Plan \($0)", due: $0 <= 3 ? "2026-11-17" : "2026-11-18") }
    let all = try Self.plan(due, now: "2026-11-16T05:00:00Z")
    #expect(all.reminders.count == 6 && all.omitted == 0)
    let tied = all.reminders.prefix(3).map(\.identifier)
    #expect(tied == tied.sorted(), "a tie is broken by identifier, the same on every device")
    let capped = try Self.plan(due.reversed(), limit: 4, now: "2026-11-16T05:00:00Z")
    #expect(capped.reminders == Array(all.reminders.prefix(4)) && capped.omitted == 2)
    #expect(try Self.plan(due, limit: 0, now: "2026-11-16T05:00:00Z").omitted == 6)
  }

  @Test func shouldChangeTheIdentifierWhenTheFireTimeOrContentChangesButNotTheOccurrence() throws {
    let now = "2026-11-16T05:00:00Z"
    let first = try #require(try Self.plan([Self.reminder(due: "2026-11-20")], now: now).reminders.first)
    #expect(try Self.plan([Self.reminder(due: "2026-11-20")], now: now).reminders.first == first)
    for (content, zone) in [
      (Self.reminder(due: "2026-11-20", lead: .oneDay), "Europe/Berlin"), (Self.reminder(name: "Films", due: "2026-11-20"), "Europe/Berlin"),
      (Self.reminder(amountMinor: 1_300, due: "2026-11-20"), "Europe/Berlin"), (Self.reminder(due: "2026-11-20"), "Asia/Tokyo"),
    ] {
      let changed = try #require(try Self.plan([content], zone: zone, now: now).reminders.first)
      #expect(changed.identifier != first.identifier && changed.occurrence == first.occurrence && changed.occurrence.id == first.occurrence.id)
    }
    #expect(Self.occurrence(due: "2026-11-20").id != Self.occurrence(due: "2026-12-20").id)
  }

  @Test func shouldDiffThePlanAgainstPendingRequestsAndLeaveForeignOnesAlone() throws {
    let plan = try Self.plan([Self.reminder(1, due: "2026-11-17"), Self.reminder(2, due: "2026-11-18")], now: "2026-11-16T05:00:00Z")
    let kept = plan.reminders[0].identifier
    let stale = Reminder.identifierPrefix + "00000000-0000-8000-8000-000000000000"
    let diff = plan.diff(against: [kept, stale, "com.shadow.apps.accrue.other"])
    #expect(diff.add == Array(plan.reminders.dropFirst()) && diff.remove == [stale])
    #expect(plan.diff(against: plan.identifiers).isEmpty)
    #expect(try Self.plan(now: "2026-11-16T05:00:00Z").diff(against: [kept]).remove == [kept])
  }

  @Test func shouldSettleTheCyclesConfirmedTodayOrYesterdayInTheAccountsZone() throws {
    let confirmed = [
      (due: "2026-10-05", at: "2026-10-05T12:00:00Z"), (due: "2026-11-04", at: "2026-11-14T22:59:59Z"), (due: "2026-11-05", at: "2026-11-14T23:00:00Z"),
      (due: "2026-12-05", at: "2026-11-16T10:00:00Z"),
    ]
    let plan = try Self.plan(confirmed: confirmed, now: "2026-11-16T12:00:00Z")
    #expect(plan.settled == [Self.occurrence(due: "2026-11-05"), Self.occurrence(due: "2026-12-05")], "from midnight in Berlin yesterday, by their due dates")
  }

  @Test func shouldRefuseAnEmptyWindowOrANegativeLimit() {
    #expect(throws: ReminderQueryError.horizonOutOfRange(0)) { try ReminderQuery(horizonDays: 0, limit: 1, device: .gmt) }
    #expect(throws: ReminderQueryError.horizonOutOfRange(32)) { try ReminderQuery(horizonDays: 32, limit: 1, device: .gmt) }
    #expect(throws: ReminderQueryError.negativeLimit(-1)) { try ReminderQuery(limit: -1, device: .gmt) }
  }
}
