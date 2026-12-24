import Foundation

/// The files that were chosen, open to the app for as long as this is kept. Copies the system or a drop made for the import alone are deleted with it.
nonisolated final class ImportFiles: Sendable {
  let urls: [URL]
  private let opened: [URL]
  private let copies: [URL]

  init(_ urls: [URL]) {
    self.urls = urls
    opened = urls.filter { $0.startAccessingSecurityScopedResource() }
    copies = urls.compactMap(Self.copy(holding:))
  }

  deinit {
    for url in opened { url.stopAccessingSecurityScopedResource() }
    for url in copies { try? FileManager.default.removeItem(at: url) }
  }

  /// Coordinated reading is what brings a file from iCloud Drive to this device. One that stays away is named by whoever reads it next.
  @concurrent
  func bringHere() async throws {
    for url in urls {
      try Task.checkCancellation()
      var fault: NSError?
      NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &fault) { _ in }
    }
  }

  private static var dropped: URL { FileManager.default.temporaryDirectory.appending(path: "Dropped", directoryHint: .isDirectory).resolvingSymlinksInPath() }
  private static var inbox: URL { URL.documentsDirectory.appending(path: "Inbox", directoryHint: .isDirectory).resolvingSymlinksInPath() }

  /// What to delete along with a file: a dropped one has a folder of its own.
  static func copy(holding url: URL) -> URL? {
    let file = url.resolvingSymlinksInPath()
    let folder = file.deletingLastPathComponent()
    if folder.deletingLastPathComponent().path(percentEncoded: false) == dropped.path(percentEncoded: false) { return folder }
    return folder.path(percentEncoded: false) == inbox.path(percentEncoded: false) ? file : nil
  }

  /// Deletes what a run that was killed left. A file the system has just handed over is on its way to a window.
  static func clearLeftovers(now: Date = .now) {
    let files = FileManager.default
    try? files.removeItem(at: dropped)
    let waiting = (try? files.contentsOfDirectory(at: inbox, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
    for url in waiting {
      guard let changed = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, now.timeIntervalSince(changed) > 86_400 else { continue }
      try? files.removeItem(at: url)
    }
  }
}
