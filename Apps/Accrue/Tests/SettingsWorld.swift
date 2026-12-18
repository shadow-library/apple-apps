import AccrueCore
import Foundation
import ShadowAppShell
import ShadowStore
import Testing

@testable import Accrue

@MainActor
final class SettingsWorld {
  let clock: TestClock
  let opened: AccrueOpenedVault
  let context: AccrueScreenContext
  private var tasks: [Task<Void, Never>] = []

  init(zone: String? = "UTC", currency: String? = "EUR", clock: AccrueClock? = nil) async throws {
    let testClock = TestClock(day: 0, minute: 720)
    self.clock = testClock
    opened = try await AccrueVaultOpener.open(.inMemory, clock: clock ?? testClock.accrue(deviceZone: TestClock.utc))
    context = AccrueScreenContext(opened)
    if let currency { try await createSettings(currency, zone: zone) }
  }

  func createSettings(_ currency: String, zone: String? = nil) async throws {
    let code = try #require(CurrencyCode(currency))
    try await context.writer.write { _, transaction in
      _ = try AccountSettingsRecord(defaultCurrency: code, enabledCurrencies: [code], timeZone: zone).create(in: &transaction)
    }
  }

  func settingsModel() async throws -> SettingsModel {
    let model = SettingsModel(context: context)
    tasks.append(Task { await model.run() })
    try await until("the settings") { model.snapshot.state.value != nil && model.today != nil }
    return model
  }

  func gate() async throws -> OnboardingGate {
    let gate = OnboardingGate()
    let store = context.store
    tasks.append(Task { await gate.run(store: store) })
    try await until("the gate's first read") { gate.state != .checking }
    return gate
  }

  func stop() {
    for task in tasks { task.cancel() }
  }

  func record() async throws -> AccountSettingsRecord? {
    try await context.store.read { transaction in try AccountSettingsRecord.read(key: .accountSettings, in: transaction).entry?.record }
  }

  func homeBudget() async throws -> BudgetRecord? {
    try await context.store.read { transaction in try BudgetRecord.read(id: HomeBudget.id, in: transaction).entry?.record }
  }
}
