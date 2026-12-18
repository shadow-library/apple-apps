import ShadowAppShell
import SwiftUI

/// One vault and what serves its screens: its AI services, sync, insights and, for the owner's vault only, exchange rates and budget closes.
@MainActor
struct AccrueRuntimeSet {
  let vault: AccrueVaultModel
  let ai: AIServices
  let sync: SyncRuntimes
  let insights: AccrueInsights
  var rates: AccrueRates?
  var closer: BudgetPeriodCloser?

  func phaseChanged(_ phase: ScenePhase) async {
    rates?.phaseChanged(isActive: phase == .active)
    closer?.phaseChanged(isActive: phase == .active)
    async let syncing: Void = sync.phaseChanged(phase)
    async let asking: Void = insights.phaseChanged(isActive: phase == .active)
    _ = await (syncing, asking)
  }
}

/// What the window runs on: the demo's set while the demo is on, the owner's otherwise. The owner's set keeps its vault and hears every scene phase while
/// the demo runs, so its sync, insights and closes still follow the app to the background and back.
@MainActor
final class AccrueWindowRuntimes {
  let owner: AccrueRuntimeSet
  let demo: AccrueDemoSession
  private let ownerVaultChanged: @MainActor () async -> Void

  init(owner: AccrueRuntimeSet, demo: AccrueDemoSession, ownerVaultChanged: @escaping @MainActor () async -> Void) {
    self.owner = owner
    self.demo = demo
    self.ownerVaultChanged = ownerVaultChanged
  }

  var active: AccrueRuntimeSet { demo.active?.runtimes ?? owner }

  var isDemo: Bool { demo.active != nil }

  /// The demo follows its own vault, and only the owner's reaches the owner's reminders and sync.
  func activeVaultChanged() async {
    if let running = demo.active { return await running.vaultChanged() }
    await ownerVaultChanged()
  }

  func phaseChanged(_ phase: ScenePhase) async {
    let sets = [owner] + (demo.active.map { [$0.runtimes] } ?? [])
    await withDiscardingTaskGroup { group in
      for set in sets { group.addTask { await set.phaseChanged(phase) } }
    }
  }
}
