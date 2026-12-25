import Foundation
import Observation

/// One window, for as long as it is open.
@MainActor
final class WindowMark {
  fileprivate var closed: () -> Void = {}

  isolated deinit { closed() }
}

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
  /// Rises with each arrival, and when a window closes that had not taken its files. It is what every window's task watches; taking files does not change it.
  private(set) var arrivals = 0

  func receive(_ url: URL, in window: WindowMark) {
    guard url.isFileURL else { return }
    waiting.removeAll { $0.url == url }
    waiting.append(Arrival(url: url, window: window))
    window.closed = { [weak self] in self?.windowClosed() }
    arrivals += 1
  }

  /// Beside another window nothing else happens then, as two windows of an iPad are both in front all the time.
  private func windowClosed() { if waiting.contains(where: { $0.window == nil }) { arrivals += 1 } }

  func take(in window: WindowMark) -> [URL] {
    let taken = waiting.filter { $0.window == nil || $0.window === window }
    waiting.removeAll { $0.window == nil || $0.window === window }
    return taken.map(\.url)
  }
}
