import Foundation
import ShadowNetworking
import Synchronization

/// Microsoft's and Google's sign-in and the account calls of both drives, for any owner: a code "code-ada" signs in as "ada". Refresh tokens rotate, so one works once.
public final class FakeSignIn: HTTPTransport {
  public struct Recorded: Sendable {
    public let url: URL
    public let authorization: String?
    public let form: String
  }

  private struct State {
    var issued = 0
    var access: [String: String] = [:]
    var refresh: [String: String] = [:]
    var requests: [Recorded] = []
    var failure: URLError.Code?
    var refusesAccount = false
  }

  private let state = Mutex(State())

  public init() {}

  public var requests: [Recorded] { state.withLock { $0.requests } }

  public func fail(with code: URLError.Code?) {
    state.withLock { $0.failure = code }
  }

  public func refuseAccount(_ refuses: Bool) {
    state.withLock { $0.refusesAccount = refuses }
  }

  public func expireAccessTokens() {
    state.withLock { $0.access = [:] }
  }

  /// Takes the app's access back, as an owner does on the drive's own page: neither the access tokens nor the refresh tokens handed out so far work any more.
  public func revokeAccess() {
    state.withLock { ($0.access, $0.refresh) = ([:], [:]) }
  }

  /// The address the sign-in page at `page` comes back to once `owner` signed in.
  public static func callback(for page: URL, owner: String) throws -> URL {
    try callback(for: page, answer: "code=code-\(owner)")
  }

  /// The address it comes back to with `answer` in place of a code, as "error=access_denied" when the owner declines.
  public static func callback(for page: URL, answer: String) throws -> URL {
    let query = URLComponents(url: page, resolvingAgainstBaseURL: false)?.queryItems ?? []
    guard let state = query.first(where: { $0.name == "state" })?.value, let redirect = query.first(where: { $0.name == "redirect_uri" })?.value,
      let url = URL(string: "\(redirect)?\(answer)&state=\(state)")
    else { throw URLError(.badURL) }
    return url
  }

  public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    guard let url = request.url else { throw URLError(.badURL) }
    let recorded = Recorded(url: url, authorization: request.value(forHTTPHeaderField: "Authorization"), form: String(decoding: request.httpBody ?? Data(), as: UTF8.self))
    let answer = try state.withLock { state throws(URLError) in
      state.requests.append(recorded)
      if let failure = state.failure { throw URLError(failure) }
      return url.path().hasSuffix("/token") ? Self.token(recorded.form, &state) : Self.api(recorded, state)
    }
    guard let response = HTTPURLResponse(url: url, statusCode: answer.status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"]) else {
      throw URLError(.badURL)
    }
    return (Data(answer.body.utf8), response)
  }

  private static func token(_ form: String, _ state: inout State) -> (status: Int, body: String) {
    let fields = Dictionary(
      form.split(separator: "&").map { pair in
        let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
        return (parts[0], parts.count > 1 ? parts[1] : "")
      }, uniquingKeysWith: { first, _ in first })
    let owner: String?
    switch fields["grant_type"] {
    case "authorization_code": owner = fields["code"].map { String($0.dropFirst("code-".count)) }
    case "refresh_token": owner = fields["refresh_token"].flatMap { state.refresh.removeValue(forKey: $0) }
    default: owner = nil
    }
    guard let owner else { return (400, #"{"error":"invalid_grant"}"#) }
    state.issued += 1
    let (access, refresh) = ("access-\(owner)-\(state.issued)", "refresh-\(owner)-\(state.issued)")
    state.access[access] = owner
    state.refresh[refresh] = owner
    return (200, #"{"access_token":"\#(access)","token_type":"Bearer","expires_in":3600,"refresh_token":"\#(refresh)"}"#)
  }

  private static func api(_ request: Recorded, _ state: State) -> (status: Int, body: String) {
    guard let owner = request.authorization.flatMap({ state.access[String($0.dropFirst("Bearer ".count))] }) else { return (401, "{}") }
    switch request.url.path() {
    case "/v1.0/me/drive/special/approot":
      return state.refusesAccount
        ? (503, "{}") : (200, #"{"id":"approot","parentReference":{"driveId":"drive-\#(owner)"},"createdBy":{"user":{"displayName":"\#(owner)"}}}"#)
    case "/drive/v3/about":
      return state.refusesAccount ? (503, "{}") : (200, #"{"user":{"permissionId":"id-\#(owner)","emailAddress":"\#(owner)@example.com"}}"#)
    case "/drive/v3/files": return (200, #"{"files":[],"incompleteSearch":false}"#)
    case "/drive/v3/changes/startPageToken": return (200, #"{"startPageToken":"1"}"#)
    case "/drive/v3/changes": return (200, #"{"changes":[],"newStartPageToken":"1"}"#)
    default: return (404, #"{"error":{"code":"itemNotFound"}}"#)
    }
  }
}
