import ShadowUITesting
import XCTest

nonisolated final class AccrueSettingsFlows: XCTestCase {
  @MainActor
  func testShouldTurnOnACurrencyForNewExpenses() throws {
    try Flow(
      id: "accrue.settings.currencies", title: "A currency turned on in Settings can be spent in, and the home currency stays on", app: "Accrue", tags: ["settings", "money"],
      launch: AccrueLaunch.everythingDefault, coverageExemptions: .menuButtons,
      steps: [
        Step("Turn on US dollars", expected: "Dollars are on, and euros, the home currency, can't be turned off.") { context in
          try context.open(.settings)
          try context.press(SettingsAccessibilityID.moneyCurrencies)
          try context.flip(SettingsAccessibilityID.currenciesToggle("USD"))
        } assertions: { context in
          try context.requireValue(SettingsAccessibilityID.currenciesToggle("USD"), "1", because: "dollars were turned on")
          try context.expectDisabled(SettingsAccessibilityID.currenciesToggle("EUR"))
        },
        Step("Spend in dollars", expected: "The expense is saved and Overview totals dollars on their own.") { context in
          try context.addExpense(amount: "12", note: "Domain", currency: "USD")
        } assertions: { context in
          try context.expectLabel(MoneyAccessibilityID.overviewSpentTotal("USD"), contains: ["$12.00"])
        },
      ]
    ).run(in: self)
  }

  @MainActor
  func testShouldKeepTimeZoneRatesAndReminderChoices() throws {
    try Flow(
      id: "accrue.settings.choices", title: "The time zone, fetching rates and reminders keep what is chosen", app: "Accrue", tags: ["settings"],
      launch: AccrueLaunch.everythingDefault, devices: [.phone],
      steps: [
        Step("Choose Brussels", expected: "The list opens at Berlin, and choosing Brussels returns to Settings.") { context in
          try context.open(.settings)
          try context.press(SettingsAccessibilityID.moneyTimeZone)
          try context.requireSelected(SettingsAccessibilityID.timeZoneRow("Europe/Berlin"))
          try context.press(SettingsAccessibilityID.timeZoneRow("Europe/Brussels"))
          try context.waitForAbsence(SettingsAccessibilityID.timeZoneRow("Europe/Brussels"))
        } assertions: { context in
          try context.requireValue(SettingsAccessibilityID.moneyTimeZone, containing: "Brussels", because: "the account's days follow the chosen time zone")
        },
        Step("Switch fetching rates", expected: "The switch keeps its new value after Settings is left and opened again.") { context in
          try context.reveal(SettingsAccessibilityID.moneyFetchRates)
          let before = context.element(SettingsAccessibilityID.moneyFetchRates).textValue
          try context.flip(SettingsAccessibilityID.moneyFetchRates)
          try context.open(.settings)
          try context.reveal(SettingsAccessibilityID.moneyFetchRates)
          try context.requireValue(SettingsAccessibilityID.moneyFetchRates, before == "1" ? "0" : "1", because: "the switch was flipped")
        },
        Step("Turn reminders off", expected: "An iPhone reminds until told otherwise, and the choice stays off after the screen is left and opened again.") { context in
          try context.press(SettingsAccessibilityID.rootReminders)
          try context.requireValue(RemindersAccessibilityID.settingsToggle, "1", because: "an iPhone reminds unless it is turned off here")
          try context.flip(RemindersAccessibilityID.settingsToggle)
          try context.requireValue(RemindersAccessibilityID.settingsToggle, "0", because: "reminders were turned off")
          try context.goBack()
          try context.press(SettingsAccessibilityID.rootReminders)
        } assertions: { context in
          try context.requireValue(RemindersAccessibilityID.settingsToggle, "0", because: "the choice belongs to this device")
        },
      ]
    ).run(in: self)
  }
}

extension FlowContext {
  fileprivate func requireSelected(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) throws {
    try waitFor(identifier, file: file, line: line)
    try waitUntil("“\(identifier)” to be selected", file: file, line: line) { self.element(identifier).isSelected }
  }
}
