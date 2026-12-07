import Foundation
import Observation

/// Files the system opens the app with (Open With, a double-click in Finder, a cold launch from a file), kept from the scene's root so none is lost while
/// the library is still opening, the welcome shows or no window has its importer yet; a window imports them once it has one.
@MainActor
@Observable
final class PendingOpens {
  private(set) var urls: [URL] = []
  /// Counts arrivals only, so a window's `.task(id:)` restarts for a new file but not when it takes one.
  private(set) var received = 0

  func receive(_ url: URL) {
    guard url.isFileURL, !urls.contains(url) else { return }
    urls.append(url)
    received += 1
  }

  func take() -> URL? {
    urls.isEmpty ? nil : urls.removeFirst()
  }
}
