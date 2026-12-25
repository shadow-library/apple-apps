import Foundation

/// A folder of its own for one import, export, restore or copy to share. It goes with its last holder, and what a killed run left goes at the next launch.
nonisolated final class TransferFolder: Sendable {
  private static let parent = "com.shadow.apps.folio.transfer"
  /// The core's own working folders.
  private static let archives = "folio-archive-"

  let url: URL

  init(in temporary: URL = FileManager.default.temporaryDirectory) throws {
    url = temporary.appending(path: "\(Self.parent)/\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
  }

  deinit {
    let url = url
    Task.detached(priority: .utility) { try? FileManager.default.removeItem(at: url) }
  }

  func file(_ name: String) -> URL { url.appending(path: name, directoryHint: .notDirectory) }

  /// Another app may still be reading what was just shared or dragged out, so its file outlives the sheet by a few minutes.
  func remain(for duration: Duration = .seconds(300)) {
    Task.detached(priority: .utility) {
      try? await Task.sleep(for: duration)
      withExtendedLifetime(self) {}
    }
  }

  static func clearLeftovers(in temporary: URL = FileManager.default.temporaryDirectory) {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: temporary.path(percentEncoded: false))) ?? []
    for name in names where name == parent || name.hasPrefix(archives) { try? FileManager.default.removeItem(at: temporary.appending(path: name)) }
  }
}
