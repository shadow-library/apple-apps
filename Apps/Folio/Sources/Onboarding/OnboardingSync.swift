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

  let look: @MainActor () async -> Reading
  /// Whether the storage is connected and no recovery phrase was ever made for what is in it.
  let lacksPhrase: @MainActor () async -> Bool

  static func live(_ sync: SyncRuntimes) -> OnboardingSync {
    OnboardingSync {
      guard !sync.isInert else { return .settled }
      guard let runtime = sync.runtime else { return .looking }
      await runtime.start()
      // Up to date is also what the status says between connecting a storage and the first look into it, so a run that began after this call has to end first.
      await runtime.changeNotice()
      return reading(runtime.status, phase: await runtime.currentPhase)
    } lacksPhrase: {
      guard let access = try? await sync.runtime?.keyServices(), access.holdsKey else { return false }
      return (try? await access.recoveryStatus()) == .notSetUp
    }
  }

  /// Only a status that says all is well counts as settled: a full storage, for example, may have stopped the run before anything was read.
  nonisolated static func reading(_ status: SyncStatus, phase: SyncPhase?) -> Reading {
    switch status {
    case .upToDate: .settled
    case .syncing: .looking
    case .off: phase == nil ? .looking : .off
    case .attentionNeeded(.awaitingKey), .attentionNeeded(.writingKeyMissing), .attentionNeeded(.keysMissing): .needsKey
    case .attentionNeeded: .stuck
    }
  }
}
