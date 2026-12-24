import FolioCore
import Foundation
import ShadowAppShell
import ShadowSyncRuntime

/// How the owner began on this device, kept in its defaults: whether the workspace syncs somewhere or stays here. Without an answer onboarding shows, and it shows
/// again after a stop, since the answer is saved last.
nonisolated enum OnboardingAnswer: String {
  case synced, local

  static let key = "com.shadow.apps.folio.onboarding.answer"
}

extension OnboardingAnswer {
  /// The owner chose a storage, but this device keeps neither a workspace nor the way to that storage, as after it was set up from a backup of another device. An empty
  /// workspace would then look like a loss, so onboarding asks for the storage again.
  @MainActor
  static func askAgainIfLost(_ workspace: FolioWorkspace, sync: SyncRuntimes, defaults: UserDefaults = AppDefaults.suite(for: .folio)) async {
    guard !sync.isInert, defaults.string(forKey: key) == synced.rawValue, let runtime = sync.runtime, case .detached? = await runtime.currentPhase else { return }
    guard (try? await BackupRestorer(workspace).isEmpty()) == true else { return }
    defaults.removeObject(forKey: key)
  }
}
