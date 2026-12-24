import Foundation
import Observation

/// Files the system opened the app with, held above every window so that none is lost while the workspace is still opening or being set up. The first window
/// that can import takes them all at once.
@MainActor
@Observable
final class IncomingFiles {
  private var waiting: [URL] = []
  /// Rises with each arrival, which is what a window's task watches; taking files does not change it.
  private(set) var arrivals = 0

  func receive(_ url: URL) {
    guard url.isFileURL, !waiting.contains(url) else { return }
    waiting.append(url)
    arrivals += 1
  }

  func takeAll() -> [URL] {
    defer { waiting = [] }
    return waiting
  }
}
