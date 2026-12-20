import AccrueCore
import Foundation
import ShadowAppShell
import ShadowCore
import ShadowStore
import Testing

@testable import Accrue

@MainActor
@Suite("SettingsModel", TestTimeLimit.standard)
struct SettingsModelTests {
  @Test("should change the time zone at once, and the account's day with it")
  func changesTheTimeZone() async throws {
    let world = try await SettingsWorld()
    defer { world.stop() }
    world.clock.set(day: 0, minute: 23 * 60)
    let model = try await world.settingsModel()

    #expect(await model.setTimeZone("Europe/Berlin"))

    #expect(try await world.record()?.timeZone == "Europe/Berlin")
    try await until("the zone in Settings") { model.account?.timeZone == "Europe/Berlin" }
    try await until("Berlin's day") { model.today == AccrueToday(date: TestClock.day(1), source: .account("Europe/Berlin")) }
    #expect(model.failure(for: .timeZone) == nil && model.saving.isEmpty)
  }

  @Test("should start the settings of a vault without any with the time zone chosen, and no budget")
  func createsTheSettings() async throws {
    let world = try await SettingsWorld(hasSettings: false)
    defer { world.stop() }
    let model = try await world.settingsModel()
    #expect(model.snapshot.state.value == .unset && model.today?.source == .device)

    #expect(await model.setTimeZone("Asia/Tokyo"))

    #expect(try await world.record() == AccountSettingsRecord(timeZone: "Asia/Tokyo"))
    #expect(try await world.budgets().isEmpty)
    try await until("the account's day") { model.today?.source == .account("Asia/Tokyo") }
    #expect(model.failure(for: .timeZone) == nil && model.saving.isEmpty)
  }

  @Test("should say when this device does not know the account's zone")
  func showsAnUnknownZone() async throws {
    let world = try await SettingsWorld()
    defer { world.stop() }
    let model = try await world.settingsModel()
    #expect(model.unknownZone == nil)

    try await MoneyFixture.setZone(world.context, "Mars/Olympus_Mons")

    try await until("the unknown zone") { model.unknownZone == "Mars/Olympus_Mons" }
    #expect(model.today?.date == TestClock.day0, "the device's own day stands in")
    #expect(SettingsCopy.offset(of: "Mars/Olympus_Mons", at: world.clock.now()) == nil)
  }
}
