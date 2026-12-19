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
  private let eur = CurrencyCode("EUR")!
  private let usd = CurrencyCode("USD")!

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

  @Test("should set no time zone before the vault has settings")
  func waitsForSettings() async throws {
    let world = try await SettingsWorld(zone: nil, currency: nil)
    defer { world.stop() }
    let model = try await world.settingsModel()
    #expect(model.snapshot.state.value == .unset && model.today?.source == .device)

    #expect(await model.setTimeZone("Asia/Tokyo") == false)
    #expect(try await world.record() == nil)
  }

  @Test("should enable and disable a currency, never the home currency")
  func editsTheCurrencies() async throws {
    let world = try await SettingsWorld()
    defer { world.stop() }
    let model = try await world.settingsModel()

    await model.setCurrency(usd, enabled: true)
    #expect(try await world.record()?.enabledCurrencies == [eur, usd])
    try await until("the enabled currency") { model.account?.enabledCurrencies == [eur, usd] }

    await model.setCurrency(eur, enabled: false)
    #expect(try await world.record()?.enabledCurrencies == [eur, usd])

    await model.setCurrency(usd, enabled: false)
    #expect(try await world.record()?.enabledCurrencies == [eur])
  }

  @Test("should set the home currency once on a vault without settings, with this device's zone and Home, and never change it after")
  func setsTheHomeCurrencyOnce() async throws {
    let world = try await SettingsWorld(currency: nil)
    defer { world.stop() }
    let model = try await world.settingsModel()
    #expect(model.snapshot.state.value == .unset)
    let gbp = CurrencyCode("GBP")!

    await model.setHomeCurrency(gbp)

    #expect(try await world.record() == AccountSettingsRecord(defaultCurrency: gbp, enabledCurrencies: [gbp], timeZone: TestClock.utc.identifier))
    #expect(try await world.homeBudget()?.currency == gbp)
    try await until("the saved currency") { model.account != nil }

    await model.setHomeCurrency(usd)
    #expect(try await world.record()?.defaultCurrency == gbp)
  }

  @Test("should say the home currency is already set when another device set it first")
  func keepsTheFirstHomeCurrency() async throws {
    let world = try await SettingsWorld()
    defer { world.stop() }

    do throws(AccrueWriteError) {
      try await SettingsModel.createSettings(usd, through: world.context.writer)
      Issue.record("a second home currency is refused")
    } catch {
      #expect(SettingsModel.presented(error)?.headline == String(localized: "Your home currency is already set.", table: "Settings"))
    }
    #expect(try await world.record()?.defaultCurrency == eur)
    #expect(try await world.homeBudget() == nil, "the refused write wrote nothing")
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
