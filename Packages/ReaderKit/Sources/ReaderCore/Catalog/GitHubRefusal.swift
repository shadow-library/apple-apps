import Foundation
import ShadowNetworking

/// What GitHub's API means by a refusal. It answers 404 rather than 403 for a repository the token cannot see, 403 as well as 429 over a rate limit, and
/// 410 for an API version it retired, which says nothing about the file asked for.
enum GitHubRefusal {
  static let minimumWait = Duration.seconds(60)
  static let maximumWait = Duration.seconds(60 * 60)

  static func error(of response: HTTPURLResponse, isIndex: Bool, at now: Date) -> CatalogError? {
    let status = response.statusCode
    return switch status {
    case 301, 308: .repositoryMoved
    case 401: .tokenRejected
    case 403, 429:
      if let wait = wait(in: response.lowercasedHeaderFields, at: now) {
        .unavailable(status: status, retryAfter: wait)
      } else {
        status == 429 ? .unavailable(status: status, retryAfter: minimumWait) : .repositoryRefused
      }
    case 404: isIndex ? .repositoryNotFound : nil
    case 410: .unexpectedStatus(status)
    default: nil
    }
  }

  /// How long to stop asking: GitHub may ban a client that goes on while limited, refuses a user's every token for a while after repeated wrong ones, and
  /// may answer a limit with a 403 that does not name it.
  static func hold(after error: CatalogError) -> Duration? {
    switch error {
    case .unavailable(_, let retryAfter?): min(retryAfter, maximumWait)
    case .tokenRejected, .repositoryRefused: minimumWait
    default: nil
    }
  }

  /// The reset is an instant on GitHub's clock, so a device's wrong clock is kept from making the wait nothing, or longer than the hour a limit lasts.
  private static func wait(in headers: [String: String], at now: Date) -> Duration? {
    if let retryAfter = NetworkError.retryAfter(in: headers) { return retryAfter }
    guard headers["x-ratelimit-remaining"]?.trimmingCharacters(in: .whitespaces) == "0" else { return nil }
    guard let reset = headers["x-ratelimit-reset"].flatMap({ TimeInterval($0.trimmingCharacters(in: .whitespaces)) }), reset.isFinite else { return minimumWait }
    let seconds = min(max(reset - now.timeIntervalSince1970, 0), TimeInterval(maximumWait.components.seconds))
    return max(.seconds(Int(seconds.rounded(.up))), minimumWait)
  }
}
