import ShadowAppShell
import ShadowSyncRuntime

/// What onboarding asks of sync.
struct OnboardingSync {
  nonisolated enum Reading: Equatable {
    /// Nothing is on its way: no storage can bring anything here, or a whole read of it has ended.
    case settled
    /// The storage is being read, or cannot be reached for the moment.
    case looking
    /// No storage is connected.
    case off
    /// What the storage holds cannot be read before a key comes from another device.
    case needsKey
    /// Something only the owner can put right.
    case stuck
  }

  /// Reads the storage, and returns once that has ended one way or another.
  let look: @MainActor () async -> Reading
  /// What sync says already, asked at each of its news: a look at every one of them would start a run that makes the next.
  let glance: @MainActor () async -> Reading
  /// Whether the storage is connected and no recovery phrase was ever made for what is in it.
  let lacksPhrase: @MainActor () async -> Bool

  static func live(_ sync: SyncRuntimes) -> OnboardingSync {
    OnboardingSync {
      guard !sync.isInert else { return .settled }
      guard let runtime = await runtime(of: sync) else { return .off }
      await runtime.start()
      // Up to date is also what the status says between connecting a storage and the first look into it, so a run that began after this call has to end first.
      await runtime.changeNotice()
      return reading(runtime.status, phase: await runtime.currentPhase)
    } glance: {
      guard !sync.isInert else { return .settled }
      guard let runtime = sync.runtime else { return .looking }
      return reading(runtime.status, phase: await runtime.currentPhase)
    } lacksPhrase: {
      guard let access = try? await sync.runtime?.keyServices(), access.holdsKey else { return false }
      return (try? await access.recoveryStatus()) == .notSetUp
    }
  }

  /// It takes a moment after the workspace opened. Without one after that, sync cannot run on this device, so nothing can be connected or arrive.
  @MainActor
  private static func runtime(of sync: SyncRuntimes) async -> SyncRuntime? {
    let deadline = ContinuousClock.now + .seconds(5)
    while sync.runtime == nil, ContinuousClock.now < deadline, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(100)) }
    return sync.runtime
  }

  /// Only a status with nothing in the way counts as settled: a full storage, for example, may have stopped the run before anything was read.
  nonisolated static func reading(_ status: SyncStatus, phase: SyncPhase?) -> Reading {
    switch status {
    case .upToDate: .settled
    case .syncing: .looking
    case .off: phase == nil ? .looking : .off
    case .attentionNeeded(.awaitingKey), .attentionNeeded(.writingKeyMissing), .attentionNeeded(.keysMissing): .needsKey
    case .attentionNeeded(let reason): reason.stops == .nothing ? .settled : .stuck
    }
  }
}
