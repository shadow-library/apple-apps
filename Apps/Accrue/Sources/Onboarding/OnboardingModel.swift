import AccrueCore
import Foundation
import Observation
import ShadowAppShell
import ShadowStore
import ShadowSyncRuntime

/// Why onboarding waits for sync before it writes. A currency's monthly budget has the same id on every device and merges with the
/// last writer winning, so a device still waiting for its key or for the other device's data would replace that device's limit.
nonisolated enum OnboardingSyncHold: Hashable, Sendable {
  case arriving
  case awaitingKey

  init?(_ status: SyncStatus) {
    switch status {
    case .syncing: self = .arriving
    case .attentionNeeded(.awaitingKey), .attentionNeeded(.keysMissing), .attentionNeeded(.writingKeyMissing): self = .awaitingKey
    case .off, .upToDate, .attentionNeeded: return nil
    }
  }
}

/// The vault gained data while onboarding was open, as when sync brought another device's: nothing is written and onboarding gives way.
nonisolated enum OnboardingRefusal: Error {
  case alreadySetUp
}

@MainActor
@Observable
final class OnboardingModel {
  private(set) var step = OnboardingStep.sync
  /// The welcome comes before the first step, and Back from the first step returns to it.
  private(set) var isWelcoming = true
  var draft: OnboardingDraft
  /// The steps whose problem shows by its field: once the owner tried to go on.
  private(set) var touched: Set<OnboardingStep> = []
  private(set) var isSaving = false
  private(set) var failure: PresentedError?
  /// The sync status of this device, which the view follows; `.off` when sync is not set up.
  var syncStatus = SyncStatus.off

  private let context: AccrueScreenContext

  init(context: AccrueScreenContext, locale: Locale = .current) {
    self.context = context
    draft = OnboardingDraft(
      currency: SettingsCurrencies.standard(for: locale), format: AmountFormat(locale: locale))
  }

  var problem: OnboardingProblem? { draft.problem(at: step) }

  var shownProblem: OnboardingProblem? { touched.contains(step) ? problem : nil }

  var isSyncOn: Bool { syncStatus != .off }

  var syncNeedsAttention: Bool {
    guard case .attentionNeeded = syncStatus else { return false }
    return true
  }

  var next: OnboardingStep? { neighbour(by: 1) }

  var previous: OnboardingStep? { neighbour(by: -1) }

  var syncHold: OnboardingSyncHold? { OnboardingSyncHold(syncStatus) }

  func start() {
    isWelcoming = false
  }

  /// The limit's problem waits until the owner tries to go on, so a half-typed amount is not called wrong.
  func setBudgetText(_ text: String) {
    draft.budgetText = text
    touched.remove(.budget)
  }

  func advance() {
    if problem != nil {
      touched.insert(step)
      return
    }
    guard let next else { return }
    failure = nil
    step = next
  }

  func back() {
    guard !isSaving else { return }
    failure = nil
    guard let previous else {
      isWelcoming = true
      return
    }
    step = previous
  }

  /// True once the vault is set up, by this write or by another device's data that arrived first. Held while sync is still bringing another device's data
  /// or waiting for its key.
  @discardableResult
  func finish() async -> Bool {
    guard step == .ready, !isSaving, syncHold == nil, draft.isComplete else { return false }
    isSaving = true
    defer { isSaving = false }
    failure = nil
    let draft = draft
    let clock = context.clock
    do {
      try await context.store.write { transaction in
        guard try OnboardingStanding.isNeeded(in: transaction) else { throw OnboardingRefusal.alreadySetUp }
        try AccountSettingsRecord().create(in: &transaction)
        let today = try clock.today().date
        try BudgetEdits.create(draft.budget, id: try BudgetEdits.monthlyID(for: draft.currency, in: transaction), today: today, in: &transaction)
      }
      return true
    } catch .aborted(let inner) where inner is OnboardingRefusal {
      return true
    } catch {
      failure = WritingErrors.presented(AccrueWriteError(error))
      return false
    }
  }

  private func neighbour(by offset: Int) -> OnboardingStep? {
    let steps = OnboardingStep.allCases
    guard let index = steps.firstIndex(of: step), steps.indices.contains(index + offset) else { return nil }
    return steps[index + offset]
  }
}
