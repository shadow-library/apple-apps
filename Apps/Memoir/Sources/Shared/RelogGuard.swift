import Foundation

/// A preset logs in one tap; the same preset tapped again within `window` asks for a second tap rather than logging twice by accident. A second tap that
/// lands within `settle` of the question is a bounce, and the question lapses after `confirmation`.
nonisolated struct RelogGuard: Sendable {
  enum Decision: Equatable, Sendable {
    case log
    case confirm
    case ignore
  }

  static let window = Duration.milliseconds(1_500)
  static let confirmation = Duration.milliseconds(4_000)
  static let settle = Duration.milliseconds(400)

  private(set) var confirming: UUID?
  private var confirmStarted: ContinuousClock.Instant?
  private var lastLog: (preset: UUID, at: ContinuousClock.Instant)?

  mutating func decide(_ preset: UUID, at now: ContinuousClock.Instant) -> Decision {
    if let started = confirmStarted, now - started >= Self.confirmation { endConfirm() }
    let confirmingSince = confirming == preset ? confirmStarted : nil
    if let confirmingSince, now - confirmingSince < Self.settle { return .ignore }
    if confirmingSince == nil, let lastLog, lastLog.preset == preset, now - lastLog.at < Self.window {
      confirming = preset
      confirmStarted = now
      return .confirm
    }
    endConfirm()
    return .log
  }

  mutating func logged(_ preset: UUID, at now: ContinuousClock.Instant) {
    lastLog = (preset, now)
  }

  mutating func endConfirm() {
    confirming = nil
    confirmStarted = nil
  }
}
