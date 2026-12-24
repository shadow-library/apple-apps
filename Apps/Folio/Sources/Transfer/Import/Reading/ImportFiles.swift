import Foundation
import Synchronization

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

  /// Coordinated reading is what brings a file from iCloud Drive to this device, which can take as long as any download. One that stays away is named by whoever
  /// reads it next.
  func bringHere() async throws {
    for url in urls {
      let arrival = Arrival()
      await withTaskCancellationHandler {
        await withCheckedContinuation { continuation in arrival.wait(for: url) { continuation.resume() } }
      } onCancel: {
        arrival.stop()
      }
      try Task.checkCancellation()
    }
  }

  private final class Arrival: Sendable {
    private struct State {
      var coordinator: NSFileCoordinator?
      var isStopped = false
    }

    private static let queue = OperationQueue()
    private let state = Mutex(State())

    func wait(for url: URL, _ done: @escaping @Sendable () -> Void) {
      let isWaiting = state.withLock { state in
        guard !state.isStopped else { return false }
        let coordinator = NSFileCoordinator()
        state.coordinator = coordinator
        coordinator.coordinate(with: [.readingIntent(with: url, options: .withoutChanges)], queue: Self.queue) { _ in done() }
        return true
      }
      if !isWaiting { done() }
    }

    func stop() {
      state.withLock { state in
        state.isStopped = true
        state.coordinator?.cancel()
      }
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
  static func clearLeftovers(dropped: URL = dropped, inbox: URL = inbox, now: Date = .now) {
    let files = FileManager.default
    try? files.removeItem(at: dropped)
    let waiting = (try? files.contentsOfDirectory(at: inbox, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
    for url in waiting {
      guard let changed = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, now.timeIntervalSince(changed) > 86_400 else { continue }
      try? files.removeItem(at: url)
    }
  }
}
