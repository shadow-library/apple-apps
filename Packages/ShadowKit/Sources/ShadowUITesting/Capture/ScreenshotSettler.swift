import Foundation

/// Retakes a screenshot until two consecutive captures match, so a shot never lands mid-animation; bounded, it returns the last capture.
struct ScreenshotSettler: Sendable {
  var interval: TimeInterval = 0.3
  var maximumPolls = 10

  func settle(capture: () -> Data?, sleep: (TimeInterval) -> Void) -> Data? {
    guard var previous = capture() else { return nil }
    for _ in 0..<maximumPolls {
      sleep(interval)
      guard let current = capture() else { return previous }
      if current == previous { return current }
      previous = current
    }
    return previous
  }
}
