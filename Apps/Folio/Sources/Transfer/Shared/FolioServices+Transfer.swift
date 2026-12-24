import FolioCore
import ShadowAppShell
import ShadowSyncRuntime

extension FolioServices {
  /// Where an attachment that is not on this device may come from, with sync's own errors, which tell the core whether asking for the next one is worth it.
  var attachmentSource: AttachmentSource? {
    guard let runtime = sync.runtime else { return nil }
    return { blob in try await runtime.fetchBlob(blob) }
  }

  nonisolated static var appVersion: String { AppVersion().version }
}
