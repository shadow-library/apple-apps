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

  init(hasSettings: Bool = true, clock: AccrueClock? = nil) async throws {
    let testClock = TestClock(day: 0, minute: 720)
    self.clock = testClock
    opened = try await AccrueVaultOpener.open(.inMemory, clock: clock ?? testClock.accrue(deviceZone: TestClock.utc))
    context = AccrueScreenContext(opened)
    if hasSettings { try await createSettings() }
  }

  func createSettings() async throws {
    try await context.writer.write { _, transaction in
      _ = try AccountSettingsRecord().create(in: &transaction)
    }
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
