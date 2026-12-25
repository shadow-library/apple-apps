import Foundation
import Observation

/// One window, for as long as it is open.
@MainActor
final class WindowMark {}

/// Files the system opened the app with, held above every window so that none is lost while the workspace is still opening or being set up. The window that got
/// them takes them all at once; when it has closed before that, any other does.
@MainActor
@Observable
final class IncomingFiles {
  private struct Arrival {
    let url: URL
    weak var window: WindowMark?
  }

  private var waiting: [Arrival] = []
  /// Rises with each arrival, which is what a window's task watches; taking files does not change it.
  private(set) var arrivals = 0

  func receive(_ url: URL, in window: WindowMark) {
    guard url.isFileURL else { return }
    waiting.removeAll { $0.url == url }
    waiting.append(Arrival(url: url, window: window))
    arrivals += 1
  }

  func take(in window: WindowMark) -> [URL] {
    let taken = waiting.filter { $0.window == nil || $0.window === window }
    waiting.removeAll { $0.window == nil || $0.window === window }
    return taken.map(\.url)
  }
}
