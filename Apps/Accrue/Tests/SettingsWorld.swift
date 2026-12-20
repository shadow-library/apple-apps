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

  init(zone: String? = "UTC", hasSettings: Bool = true, clock: AccrueClock? = nil) async throws {
    let testClock = TestClock(day: 0, minute: 720)
    self.clock = testClock
    opened = try await AccrueVaultOpener.open(.inMemory, clock: clock ?? testClock.accrue(deviceZone: TestClock.utc))
    context = AccrueScreenContext(opened)
    if hasSettings { try await createSettings(zone: zone) }
  }

  func createSettings(zone: String? = nil) async throws {
    try await context.writer.write { _, transaction in
      _ = try AccountSettingsRecord(timeZone: zone).create(in: &transaction)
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

  func budgets() async throws -> [LiveBudget] {
    try await context.store.read { transaction in try Budgets.live(in: transaction).live }
  }
}
