import Foundation

/// Two consecutive matching frames are the settled screen, unless they are blank: a blank frame never settles, and when every poll was blank the last one
/// is kept so the report shows what was there.
public struct ScreenshotSettler: Sendable {
  public var interval: TimeInterval = 0.3
  public var maximumPolls = 10

  public init(interval: TimeInterval = 0.3, maximumPolls: Int = 10) {
    self.interval = interval
    self.maximumPolls = maximumPolls
  }

  public func settle(capture: () -> Data?, sleep: (TimeInterval) -> Void, isBlank: (Data) -> Bool = { _ in false }) -> Data? {
    guard var previous = capture() else { return nil }
    for _ in 0..<maximumPolls {
      sleep(interval)
      guard let current = capture() else { return previous }
      if current == previous, !isBlank(current) { return current }
      previous = current
    }
    return previous
  }
}
