import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import AccrueCore

@Suite("Account zone", TestTimeLimit.quick)
struct AccountZoneTests {
  private static let berlin = TimeZone(identifier: "Europe/Berlin")!

  @Test func shouldMeasureDaysInTheZoneTheSettingsNameElseTheDevices() throws {
    let tokyo = AccountZone(identifier: "Asia/Tokyo").resolve(device: Self.berlin)
    #expect(tokyo.source == .account("Asia/Tokyo") && tokyo.clock.timeZone.identifier == "Asia/Tokyo")
    let unset = AccountZone.unset.resolve(device: Self.berlin)
    #expect(unset.source == .device && unset.clock.timeZone == Self.berlin)
  }

  @Test func shouldSayWhenThisDeviceDoesNotKnowTheZoneAndFollowTheDevice() {
    let unknown = AccountZone(identifier: "Mars/Olympus_Mons").resolve(device: Self.berlin)
    #expect(unknown.source == .unknownZone("Mars/Olympus_Mons") && unknown.clock.timeZone == Self.berlin)
  }

  @Test func shouldReadTheZoneAndTheOwnersDayFromTheSettings() async throws {
    let store = try AccrueStore.openInMemory()
    let instant = Date(timeIntervalSince1970: TimeInterval(MoneyReadsFixture.millis(FinanceFixture.today, hour: 20)) / 1000)
    #expect(try await AccountZone.load(from: store) == .unset)
    let before = try await store.write { transaction in try EditMoment.read(instant, device: .gmt, in: transaction) }
    #expect(before == MoneyReadsFixture.moment(on: FinanceFixture.today, hour: 20))

    var settings = MoneyReadsFixture.settings()
    settings.timeZone = "Asia/Tokyo"
    try await MoneyReadsFixture.seed(store, [settings])
    #expect(try await AccountZone.load(from: store) == AccountZone(identifier: "Asia/Tokyo"))
    let after = try await store.write { transaction in try EditMoment.read(instant, device: .gmt, in: transaction) }
    #expect(after.today == FinanceFixture.today.adding(days: 1) && after.instantMillis == before.instantMillis, "05:00 the next day in Tokyo")
  }
}
