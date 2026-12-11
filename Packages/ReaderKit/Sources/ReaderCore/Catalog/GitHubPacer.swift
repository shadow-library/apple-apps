import Foundation

/// GitHub allows a user 900 requests a minute, counted across all their tokens and repositories.
actor GitHubPacer {
  static let shared = GitHubPacer()
  static let burst = 100
  static let interval = Duration.milliseconds(100)

  private struct Holder: Hashable {
    let token: Int
    var catalog: URL?
  }

  private struct Refusal {
    let error: CatalogError
    let until: Duration
  }

  private let now: @Sendable () -> Duration
  private let sleep: @Sendable (Duration) async throws -> Void
  private var booked = Duration.zero
  private var refusals = [Holder: Refusal]()

  init(
    now: @escaping @Sendable () -> Duration = GitHubPacer.uptime(), sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
  ) {
    self.now = now
    self.sleep = sleep
  }

  static func uptime() -> @Sendable () -> Duration {
    let start = ContinuousClock.now
    return { ContinuousClock.now - start }
  }

  /// Reads the token again after every wait, so one removed or replaced meanwhile is never sent, and books nothing for a request without one.
  func admit(to catalog: URL, isIndex: Bool, reading savedToken: @Sendable () throws -> String) async throws -> String {
    while true {
      try Task.checkCancellation()
      let token = try savedToken()
      let holders = [Holder(token: token.hashValue)] + (isIndex ? [] : [Holder(token: token.hashValue, catalog: catalog)])
      let now = now()
      if let refusal = holders.compactMap({ refusals[$0] }).first(where: { $0.until > now }) { throw refusal.error.waiting(refusal.until - now) }
      let wait = booked - now - Self.interval * (Self.burst - 1)
      guard wait > .zero else {
        booked = max(booked, now) + Self.interval
        return token
      }
      try await sleep(wait)
    }
  }

  func hold(token: String, to catalog: URL, after error: CatalogError) {
    guard let wait = GitHubRefusal.hold(after: error) else { return }
    var holder = Holder(token: token.hashValue)
    if case .repositoryRefused = error { holder.catalog = catalog }
    let now = now()
    refusals = refusals.filter { $0.value.until > now }
    guard now + wait > refusals[holder]?.until ?? .zero else { return }
    refusals[holder] = Refusal(error: error, until: now + wait)
  }

  func release(token: String, to catalog: URL) {
    refusals[Holder(token: token.hashValue, catalog: catalog)] = nil
  }
}

extension CatalogError {
  fileprivate func waiting(_ wait: Duration) -> CatalogError {
    guard case .unavailable(let status, _) = self else { return self }
    return .unavailable(status: status, retryAfter: wait)
  }
}
