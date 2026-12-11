import CryptoKit
import Foundation
import ShadowNetworking
import ShadowSyncS3
import Synchronization
import Testing

@testable import ReaderCore

struct WireEntry: Equatable, CustomStringConvertible, Sendable {
  var request: URLRequest
  var path: String
  var status: Int
  var etag: String?

  var ifNoneMatch: String? { request.value(forHTTPHeaderField: "If-None-Match") }
  var range: String? { request.value(forHTTPHeaderField: "Range") }
  var ifRange: String? { request.value(forHTTPHeaderField: "If-Range") }

  var description: String {
    var line = path
    if ifNoneMatch != nil { line += " [if-none-match]" }
    if let range { line += " [range \(range)]" }
    if let ifRange { line += " [if-range \(ifRange)]" }
    return "\(line) -> \(status)"
  }
}

final class ProofWire: HTTPStreamingTransport, DownloadTransport {
  private struct State {
    var entries: [WireEntry] = []
    var cuts: [String: Int] = [:]
    var honoursRange = true
  }

  private let inner: any HTTPStreamingTransport & DownloadTransport
  private let label: @Sendable (URL) -> String
  private let state = Mutex(State())

  init(_ inner: any HTTPStreamingTransport & DownloadTransport, label: @escaping @Sendable (URL) -> String) {
    self.inner = inner
    self.label = label
  }

  var entries: [WireEntry] { state.withLock { $0.entries } }
  var mark: Int { state.withLock { $0.entries.count } }

  func since(_ mark: Int) -> [WireEntry] { Array(entries.dropFirst(mark)) }

  func lines(since mark: Int) -> [String] { since(mark).map(\.description) }

  func cut(_ path: String, after bytes: Int) { state.withLock { $0.cuts[path] = bytes } }

  func ignoreRange() { state.withLock { $0.honoursRange = false } }

  func stream(_ request: URLRequest) async throws -> HTTPStreamingResponse {
    guard let url = request.url else { throw URLError(.badURL) }
    let path = label(url)
    var forwarded = request
    let range = request.value(forHTTPHeaderField: "Range").flatMap(Self.start(of:))
    if range != nil {
      forwarded.setValue(nil, forHTTPHeaderField: "Range")
      forwarded.setValue(nil, forHTTPHeaderField: "If-Range")
    }
    let answered = try await inner.stream(forwarded)
    let headers = answered.response.allHeaderFields as? [String: String] ?? [:]
    let etag = answered.response.lowercasedHeaderFields["etag"]
    let honours = state.withLock { $0.honoursRange }
    let cutAt = answered.response.statusCode == 200 && range == nil ? state.withLock { $0.cuts.removeValue(forKey: path) } : nil
    var served = answered
    if answered.response.statusCode == 200, range != nil || cutAt != nil {
      var data = Data()
      for try await chunk in answered.body { data.append(chunk) }
      var headers = headers
      var status = 200
      if let range, honours, request.value(forHTTPHeaderField: "If-Range").map({ $0 == etag }) ?? true, range < data.count {
        status = 206
        headers["Content-Range"] = "bytes \(range)-\(data.count - 1)/\(data.count)"
        data = data.subdata(in: range..<data.count)
      }
      let failure = cutAt.map { _ in URLError(.networkConnectionLost) }
      let body = cutAt.map { data.prefix($0) } ?? data
      served = HTTPStreamingResponse(
        response: try Self.response(status, headers: headers, to: url),
        body: AsyncThrowingStream { continuation in
          continuation.yield(Data(body))
          continuation.finish(throwing: failure)
        })
    }
    let entry = WireEntry(request: request, path: path, status: served.response.statusCode, etag: etag)
    state.withLock { $0.entries.append(entry) }
    return served
  }

  func download(_ request: URLRequest) async throws -> HTTPStreamingResponse { try await stream(request) }

  private static func start(of range: String) -> Int? {
    guard range.hasPrefix("bytes="), range.hasSuffix("-") else { return nil }
    return Int(range.dropFirst("bytes=".count).dropLast())
  }

  private static func response(_ status: Int, headers: [String: String], to url: URL) throws -> HTTPURLResponse {
    guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers) else { throw URLError(.badURL) }
    return response
  }
}

enum ProofKind: String, CaseIterable, Sendable, CustomTestStringConvertible {
  case plain
  case token
  case s3
  case r2
  case r2eu
  case amazon
  case gitHub

  static let account = "0123456789abcdef0123456789abcdef"

  var testDescription: String { rawValue }

  var location: S3CatalogLocation? {
    switch self {
    case .r2: try? S3CatalogLocation(provider: .cloudflare(account: Self.account, jurisdiction: .automatic), bucket: "novels", folder: "reader")
    case .r2eu: try? S3CatalogLocation(provider: .cloudflare(account: Self.account, jurisdiction: .eu), bucket: "novels", folder: "reader")
    case .amazon: try? S3CatalogLocation(provider: .amazon(region: "eu-west-1"), bucket: "novels", folder: "reader")
    case .plain, .token, .s3, .gitHub: nil
    }
  }

  var signsWithKeys: Bool { self == .s3 || location != nil }

  var address: String { location?.url.text ?? (self == .gitHub ? GitHubFront.address : CatalogFixtures.base) }

  var region: String { location?.region ?? "eu-west-1" }
}

struct Relocated: HTTPStreamingTransport, DownloadTransport {
  let server: CatalogServer
  let prefix: String

  func stream(_ request: URLRequest) async throws -> HTTPStreamingResponse {
    guard let original = request.url, original.absoluteString.hasPrefix(prefix), let inner = URL(string: CatalogFixtures.base + original.absoluteString.dropFirst(prefix.count))
    else {
      return try await server.stream(request)
    }
    var forwarded = request
    forwarded.url = inner
    let answered = try await server.stream(forwarded)
    guard
      let response = HTTPURLResponse(
        url: original, statusCode: answered.response.statusCode, httpVersion: "HTTP/1.1", headerFields: answered.response.allHeaderFields as? [String: String])
    else { throw URLError(.badURL) }
    return HTTPStreamingResponse(response: response, body: answered.body)
  }

  func download(_ request: URLRequest) async throws -> HTTPStreamingResponse { try await stream(request) }
}

struct ProofAccess: Sendable {
  static let keyID = "AKIAPROOFEXAMPLE0001"
  static let secret = "proofSecretAccessKey/0123456789abcdefghijklmn"
  static let instant = UpdateHarness.now

  let kind: ProofKind
  let credentials: FixedCredentials?
  let token: String?
  let host: String
  let wire: ProofWire
  let front: GitHubFront?

  init(_ kind: ProofKind, server: CatalogServer) throws {
    self.kind = kind
    token =
      switch kind {
      case .token: "proof-token-\(UUID().uuidString.lowercased())"
      case .gitHub: "github_pat_\(UUID().uuidString.lowercased())"
      default: nil
      }
    credentials =
      switch kind {
      case .plain: nil
      case .token, .gitHub: FixedCredentials(token: token)
      default: FixedCredentials(.s3(try .init(accessKeyID: Self.keyID, secretAccessKey: Self.secret), region: kind.region))
      }
    let front = kind == .gitHub ? GitHubFront(server) : nil
    self.front = front
    host = kind == .gitHub ? "api.github.com" : URL(string: kind.address)?.host(percentEncoded: false) ?? ""
    let prefix = kind == .gitHub ? GitHubFront.contents : kind.address
    let suffix = kind == .gitHub ? "?ref=main" : ""
    let relocated: any HTTPStreamingTransport & DownloadTransport = kind.location == nil ? server : Relocated(server: server, prefix: prefix)
    let inner: any HTTPStreamingTransport & DownloadTransport = front ?? relocated
    wire = ProofWire(inner) { url in
      let text = url.absoluteString
      guard text.hasPrefix(prefix), text.hasSuffix(suffix) else { return "STRAY \(text)" }
      return String(text.dropFirst(prefix.count).dropLast(suffix.count))
    }
  }

  func violations(since mark: Int) -> [String] {
    var found = [String]()
    for entry in wire.since(mark) {
      let request = entry.request
      let name = entry.description
      guard let url = request.url, url.scheme == "https", url.host(percentEncoded: false) == host, !entry.path.hasPrefix("STRAY") else {
        found.append("\(name): not sent to https://\(host)")
        continue
      }
      let fields = request.allHTTPHeaderFields ?? [:]
      let authorization = request.value(forHTTPHeaderField: "Authorization")
      if request.value(forHTTPHeaderField: "Cookie") != nil || request.httpShouldHandleCookies { found.append("\(name): cookies") }
      if request.value(forHTTPHeaderField: "User-Agent") != "novel-catalog" { found.append("\(name): user agent") }
      switch kind {
      case .plain:
        if authorization != nil { found.append("\(name): unexpected Authorization") }
      case .token:
        if authorization != "Bearer \(token ?? "")" { found.append("\(name): Authorization") }
      case .gitHub:
        if authorization != "Bearer \(token ?? "")" { found.append("\(name): Authorization") }
        if request.value(forHTTPHeaderField: "Accept") != "application/vnd.github.raw+json" { found.append("\(name): Accept") }
        if request.value(forHTTPHeaderField: "X-GitHub-Api-Version") != "2026-03-10" { found.append("\(name): API version") }
        if url.query(percentEncoded: true) != "ref=main" { found.append("\(name): ref") }
      default:
        found += SigV4Check.violations(in: request, keyID: Self.keyID, secret: Self.secret, region: kind.region, at: Self.instant).map { "\(name): \($0)" }
        if url.path(percentEncoded: true) != (URL(string: kind.address)?.path(percentEncoded: true) ?? "") + entry.path { found.append("\(name): signed path") }
      }
      let elsewhere = [url.absoluteString] + fields.filter { $0.key.lowercased() != "authorization" }.values
      for secret in [Self.secret, token].compactMap({ $0 }) where elsewhere.contains(where: { $0.contains(secret) }) { found.append("\(name): a secret outside Authorization") }
      if kind.signsWithKeys, authorization?.contains(Self.secret) == true { found.append("\(name): the secret key is sent") }
    }
    if let front, !front.strays.isEmpty { found.append("GitHub front saw \(front.strays.count) stray requests") }
    return found
  }
}

enum SigV4Check {
  static func violations(in request: URLRequest, keyID: String, secret: String, region: String, at instant: Date) -> [String] {
    guard let url = request.url, let authorization = request.value(forHTTPHeaderField: "Authorization") else { return ["no Authorization"] }
    let prefix = "AWS4-HMAC-SHA256 "
    guard authorization.hasPrefix(prefix) else { return ["not an AWS4-HMAC-SHA256 header"] }
    var fields = [String: String]()
    for part in authorization.dropFirst(prefix.count).split(separator: ",") {
      let pair = part.split(separator: "=", maxSplits: 1).map(String.init)
      if pair.count == 2 { fields[pair[0].trimmingCharacters(in: .whitespaces)] = pair[1] }
    }
    guard let credential = fields["Credential"], let signed = fields["SignedHeaders"], let signature = fields["Signature"] else { return ["fields missing"] }
    let stamp = format(instant, "yyyyMMdd'T'HHmmss'Z'")
    let day = String(stamp.prefix(8))
    let scope = "\(day)/\(region)/s3/aws4_request"
    var found = [String]()
    if credential != "\(keyID)/\(scope)" { found.append("credential scope") }
    if request.value(forHTTPHeaderField: "x-amz-date") != stamp { found.append("x-amz-date") }
    let empty = hex(SHA256.hash(data: Data()))
    if request.value(forHTTPHeaderField: "x-amz-content-sha256") != empty { found.append("x-amz-content-sha256") }
    let names = signed.split(separator: ";").map(String.init)
    if names != names.sorted() { found.append("signed headers unsorted") }
    for required in ["host", "x-amz-content-sha256", "x-amz-date"] + (request.value(forHTTPHeaderField: "Range") == nil ? [] : ["range"]) where !names.contains(required) {
      found.append("\(required) not signed")
    }
    if names.contains("authorization") || names.contains("if-none-match") || names.contains("if-range") { found.append("signs a header a front end may change") }
    let authority = (url.host(percentEncoded: false) ?? "") + (url.port.map { ![80, 443].contains($0) ? ":\($0)" : "" } ?? "")
    let headers = names.map { name in
      "\(name):\((name == "host" ? authority : request.value(forHTTPHeaderField: name) ?? "").trimmingCharacters(in: .whitespaces))\n"
    }.joined()
    let path = url.path(percentEncoded: true)
    let canonical = ["GET", path.isEmpty ? "/" : path, url.query(percentEncoded: true) ?? "", headers, signed, empty].joined(separator: "\n")
    let toSign = ["AWS4-HMAC-SHA256", stamp, scope, hex(SHA256.hash(data: Data(canonical.utf8)))].joined(separator: "\n")
    var key = mac(Data("AWS4\(secret)".utf8), day)
    for part in [region, "s3", "aws4_request"] { key = mac(key, part) }
    if hex(HMAC<SHA256>.authenticationCode(for: Data(toSign.utf8), using: SymmetricKey(data: key))) != signature { found.append("signature does not verify") }
    return found
  }

  private static func mac(_ key: Data, _ message: String) -> Data {
    Data(HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: SymmetricKey(data: key)))
  }

  private static func hex(_ bytes: some Sequence<UInt8>) -> String { bytes.map { String(format: "%02x", $0) }.joined() }

  private static func format(_ date: Date, _ pattern: String) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(identifier: "UTC")
    formatter.dateFormat = pattern
    return formatter.string(from: date)
  }
}
