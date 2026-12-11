import Foundation
import ShadowNetworking
import Synchronization

@testable import ReaderCore

/// Answers a GitHub catalog's requests from a ``CatalogServer``, as GitHub's contents API would for that repository, and nothing else: any other host,
/// path or query is recorded as a stray, so a test can tell that none was sent.
final class GitHubFront: HTTPStreamingTransport, DownloadTransport {
  static let address = "https://github.com/ines/novels/tree/main/library/"
  static let contents = "https://api.github.com/repos/ines/novels/contents/library/"

  struct Answer: Sendable {
    var status: Int
    var headers: [String: String] = [:]
  }

  private struct State {
    var requests: [URLRequest] = []
    var strays: [URL?] = []
    var answers: [String: Answer] = [:]
    var everything: Answer?
    var ignoresValidators = false
    var arrivals: [String: @Sendable () throws -> Void] = [:]
  }

  private let server: CatalogServer
  private let contents: String
  private let query: String
  private let state = Mutex(State())

  init(_ server: CatalogServer = CatalogServer(), contents: String = GitHubFront.contents, query: String = "?ref=main") {
    self.server = server
    self.contents = contents
    self.query = query
  }

  var requests: [URLRequest] { state.withLock { $0.requests } }
  var strays: [URL?] { state.withLock { $0.strays } }

  func answer(_ path: String, _ answer: Answer?) { state.withLock { $0.answers[path] = answer } }

  func answerEverything(_ answer: Answer?) { state.withLock { $0.everything = answer } }

  func ignoreValidators() { state.withLock { $0.ignoresValidators = true } }

  /// Runs `action` once, when the next request for `path` arrives and before it is answered.
  func onArrival(of path: String, _ action: @escaping @Sendable () throws -> Void) { state.withLock { $0.arrivals[path] = action } }

  func paths() -> [String] { requests.compactMap { $0.url.flatMap(path) } }

  func stream(_ request: URLRequest) async throws -> HTTPStreamingResponse {
    let path = request.url.flatMap(path)
    if let path, let action = state.withLock({ $0.arrivals.removeValue(forKey: path) }) { try action() }
    let scripted = state.withLock { state -> Answer? in
      state.requests.append(request)
      if path == nil { state.strays.append(request.url) }
      return state.everything ?? path.flatMap { state.answers[$0] }
    }
    guard let url = request.url, let path, let inner = URL(string: CatalogFixtures.base + path) else { return try Self.response(404, to: request.url, body: nil) }
    if let scripted { return try Self.response(scripted.status, headers: scripted.headers, to: url, body: nil) }
    var forwarded = request
    forwarded.url = inner
    if state.withLock({ $0.ignoresValidators }) { forwarded.setValue(nil, forHTTPHeaderField: "If-None-Match") }
    let answered = try await server.stream(forwarded)
    return try Self.response(answered.response.statusCode, headers: answered.response.allHeaderFields as? [String: String] ?? [:], to: url, body: answered.body)
  }

  func download(_ request: URLRequest) async throws -> HTTPStreamingResponse { try await stream(request) }

  private func path(of url: URL) -> String? {
    let text = url.absoluteString
    guard text.hasPrefix(contents), text.hasSuffix(query) else { return nil }
    return String(text.dropFirst(contents.count).dropLast(query.count))
  }

  private static func response(_ status: Int, headers: [String: String] = [:], to url: URL?, body: AsyncThrowingStream<Data, any Error>?) throws -> HTTPStreamingResponse {
    guard let url, let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers) else { throw URLError(.badURL) }
    return HTTPStreamingResponse(response: response, body: body ?? AsyncThrowingStream { $0.finish() })
  }
}

extension GitHubPacer {
  func admit(token: String, to catalog: URL, isIndex: Bool) async throws {
    _ = try await admit(to: catalog, isIndex: isIndex) { token }
  }
}

/// A clock that moves only when something sleeps on it.
final class ManualUptime: Sendable {
  private let state = Mutex<(now: Duration, slept: [Duration])>((.zero, []))

  var now: Duration { state.withLock { $0.now } }
  var slept: [Duration] { state.withLock { $0.slept } }

  func advance(by duration: Duration) { state.withLock { $0.now += duration } }

  func pacer() -> GitHubPacer {
    GitHubPacer(
      now: { self.now },
      sleep: { duration in
        try Task.checkCancellation()
        self.state.withLock {
          $0.now += duration
          $0.slept.append(duration)
        }
      })
  }
}
