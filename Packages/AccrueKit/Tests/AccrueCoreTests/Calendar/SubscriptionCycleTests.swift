import AccrueCore
import Testing

@Suite("Subscription cycles", TestTimeLimit.quick)
struct SubscriptionCycleTests {
  @Test func shouldAdvanceDueDatesAsTheReferenceDoes() throws {
    try CalendarVectors.check("subscription.json", "advanceDueDate") { input in
      let frequency: BillingFrequency =
        switch try input["frequency"].string {
        case "weekly": .weekly
        case "monthly": .monthly
        case "quarterly": .quarterly
        case "yearly": .yearly
        case "custom": .custom(intervalDays: try input["customIntervalDays"].optionalInt)
        default: throw FixtureError.malformed("\(input) has no billing frequency")
        }
      let cycle = try SubscriptionCycle(frequency: frequency, billingDay: try input["billingDay"].int)
      return FixtureValue(try require(cycle.advanceDueDate(from: try input["from"].localDate), "\(input) leaves the range"))
    }
  }

  @Test func shouldReturnToTheBillingDayAfterAShortMonthAndRefuseOneOutside1To31() throws {
    let date = MoneyReadsFixture.date
    #expect(throws: CalendarError.billingDayOutOfRange(0)) { try SubscriptionCycle(frequency: .monthly, billingDay: 0) }
    #expect(throws: CalendarError.billingDayOutOfRange(32)) { try SubscriptionCycle(frequency: .monthly, billingDay: 32) }
    #expect(try SubscriptionCycle(frequency: .monthly, billingDay: 31).advanceDueDate(from: date("2026-02-28")) == date("2026-03-31"))
    #expect(try SubscriptionCycle(frequency: .custom(intervalDays: nil), billingDay: 1).advanceDueDate(from: date("2026-08-10")) == date("2026-09-09"))
    #expect(try SubscriptionCycle(frequency: .custom(intervalDays: 0), billingDay: 1).advanceDueDate(from: date("2026-08-10")) == date("2026-08-10"))
    #expect(try SubscriptionCycle(frequency: .yearly, billingDay: 31).advanceDueDate(from: date("9999-01-31")) == nil)
  }
}
