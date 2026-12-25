import NovelForgeCore
import OSLog
import ShadowAppShell
import ShadowStore

extension AppIdentity {
  nonisolated static let novelForge = AppIdentity(
    id: "com.shadow.apps.novelforge", displayName: "Novel Forge", vaultNoun: "library", vaultTitle: "Library", exampleBucketName: "my-novels")
}

typealias NovelForgeVault = VaultModel<VaultStore>

extension VaultModel where Opened == VaultStore {
  nonisolated private static var logger: Logger { Logger(subsystem: "com.shadow.apps.novelforge", category: "library") }

  var store: VaultStore? { opened }

  /// At launch and each return to the foreground, since a deletion made on another device, or an edit made on one before it heard of a deletion, arrives by sync.
  func sweepDeletedNovels() async {
    guard let store else { return }
    do throws(StoreError) {
      try await store.sweepDeletedNovels()
    } catch {
      Self.logger.error("Deleted novels could not be swept code=\(error.code, privacy: .public)")
    }
  }
}
