#if DEBUG
  import Foundation
  import ShadowCore

  /// Debug builds only: the launch's clock for an app to map onto its own: the device's time, a frozen instant, or the instant moving on with the
  /// monotonic time since launch, so a device clock change during a run never shows.
  public nonisolated struct UITestClock: Sendable {
    public let mode: UITestLaunchOptions.Clock
    private let launchedAt: ContinuousClock.Instant
    private let monotonic: @Sendable () -> ContinuousClock.Instant

    public init(
      _ mode: UITestLaunchOptions.Clock, launchedAt: ContinuousClock.Instant, monotonic: @escaping @Sendable () -> ContinuousClock.Instant = { .now }
    ) {
      self.mode = mode
      self.launchedAt = launchedAt
      self.monotonic = monotonic
    }

    public func now() -> Date {
      switch mode {
      case .system: return Date()
      case .fixed(let instant, .frozen): return instant
      case .fixed(let instant, .running):
        let elapsed = (monotonic() - launchedAt).components
        return instant.addingTimeInterval(Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18)
      }
    }
  }
#endif
