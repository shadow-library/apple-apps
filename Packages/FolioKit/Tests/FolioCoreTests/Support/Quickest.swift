import Foundation

/// The quickest of up to three runs, ending with the first within the limit: what the work takes, and not what else a busy machine does meanwhile.
nonisolated(nonsending) func quickest(within limit: Duration, _ work: () async throws -> Void) async rethrows -> Duration {
  let clock = ContinuousClock()
  var best = Duration.seconds(Int64.max / 4)
  for _ in 0..<3 where best >= limit {
    let start = clock.now
    try await work()
    best = min(best, start.duration(to: clock.now))
  }
  return best
}
