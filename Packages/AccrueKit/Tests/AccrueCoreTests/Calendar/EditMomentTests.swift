import Foundation
import ShadowStore
import Testing

@testable import AccrueCore

@Suite("Edit moment", TestTimeLimit.quick)
struct EditMomentTests {
  @Test func shouldTakeTheDayFromTheDevicesZone() throws {
    let millis = MoneyReadsFixture.millis(FinanceFixture.today, hour: 20)
    let instant = Date(timeIntervalSince1970: TimeInterval(millis) / 1000)
    #expect(try EditMoment(instant, in: .gmt) == MoneyReadsFixture.moment(on: FinanceFixture.today, hour: 20))
    let tokyo = try EditMoment(instant, in: try #require(TimeZone(identifier: "Asia/Tokyo")))
    #expect(tokyo.today == FinanceFixture.today.adding(days: 1) && tokyo.instantMillis == millis, "05:00 the next day in Tokyo")
  }
}
