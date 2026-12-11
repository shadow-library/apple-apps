import Foundation
import ShadowNetworking
import ShadowReading
import ShadowSyncS3
import Synchronization
import Testing

@testable import ReaderCore

private enum LiveEnvironment {
  static let values = ProcessInfo.processInfo.environment

  static func value(_ name: String) -> String? {
    values["SHADOW_CATALOG_LIVE_\(name)"].flatMap { $0.isEmpty ? nil : $0 }
  }

  static func isConfigured(_ names: [String]) -> Bool { names.allSatisfy { value($0) != nil } }

  static let s3 = isConfigured(["S3_URL", "S3_REGION", "S3_ACCESS_KEY_ID", "S3_SECRET_ACCESS_KEY"])
  static let r2 = isConfigured(["R2_ACCOUNT", "R2_BUCKET", "R2_ACCESS_KEY_ID", "R2_SECRET_ACCESS_KEY"])
  static let gitHub = isConfigured(["GITHUB_URL", "GITHUB_TOKEN"])
}

/// A failure prints what it was thrown with, so only a step and a safe code or status go in.
private struct LiveFailure: Error, CustomStringConvertible {
  let step: String
  let detail: String

  var description: String { "\(step): \(detail)" }
}

private final class StatusTap: HTTPStreamingTransport, DownloadTransport {
  private let inner: any HTTPStreamingTransport & DownloadTransport
  private let seen = Mutex<Int?>(nil)

  init(_ inner: any HTTPStreamingTransport & DownloadTransport) {
    self.inner = inner
  }

  var status: Int { seen.withLock { $0 ?? 0 } }

  func stream(_ request: URLRequest) async throws -> HTTPStreamingResponse {
    let answered = try await inner.stream(request)
    seen.withLock { $0 = answered.response.statusCode }
    return answered
  }

  func download(_ request: URLRequest) async throws -> HTTPStreamingResponse { try await stream(request) }
}

private final class LiveWire: DownloadTransport {
  private struct State {
    var requests: [(range: Bool, status: Int)] = []
    var cutAfter: Int?
  }

  private let inner: any DownloadTransport
  private let state = Mutex(State())

  init(_ inner: any DownloadTransport) {
    self.inner = inner
  }

  var requests: [(range: Bool, status: Int)] { state.withLock { $0.requests } }

  func cutNextBody(after bytes: Int) { state.withLock { $0.cutAfter = bytes } }

  func download(_ request: URLRequest) async throws -> HTTPStreamingResponse {
    let answered = try await inner.download(request)
    let status = answered.response.statusCode
    let cut = state.withLock { state -> Int? in
      state.requests.append((request.value(forHTTPHeaderField: "Range") != nil, status))
      return status == 200 ? state.cutAfter.take() : nil
    }
    guard let cut else { return answered }
    let (stream, continuation) = AsyncThrowingStream<Data, any Error>.makeStream()
    let pump = Task {
      var sent = 0
      do {
        for try await chunk in answered.body {
          let piece = chunk.prefix(cut - sent)
          continuation.yield(Data(piece))
          sent += piece.count
          if sent >= cut { break }
        }
        continuation.finish(throwing: URLError(.networkConnectionLost))
      } catch {
        continuation.finish(throwing: error)
      }
    }
    continuation.onTermination = { _ in pump.cancel() }
    return HTTPStreamingResponse(response: answered.response, body: stream)
  }
}

extension Optional {
  fileprivate mutating func take() -> Wrapped? {
    defer { self = nil }
    return self
  }
}

private struct LiveCheck {
  enum Address {
    case gitHub
    case s3(region: String, confirmedHost: String?)
    case built
  }

  enum Outcome: Equatable {
    case honoured
    case restarted
    case answered(Int)
  }

  let kind: String
  let address: Address
  let url: String
  let credential: CatalogCredential
  let unknownCredential: CatalogCredential
  let refusals: Set<String>
  let missingHint: String
  var probes: [(label: String, credential: CatalogCredential)] = []
  var report: @Sendable (String) -> Void = { print($0) }
  var host: any HTTPStreamingTransport & DownloadTransport = CatalogClient.defaultTransport()

  static func label(_ error: CatalogError) -> String {
    switch error {
    case .transport(let error): "\(error.code) (URLError \(error.errorCode))"
    case .unauthorized(let status), .unexpectedStatus(let status), .unavailable(let status, _): "\(error.code) (status \(status))"
    default: error.code
    }
  }

  private func note(_ text: String) {
    report("catalog-live[\(kind)]: \(text)")
  }

  private func checkAddress() throws {
    guard let source = SourceURL(url), let components = URLComponents(string: url), components.scheme == "https" else {
      throw LiveFailure(step: "address", detail: "the address must be an https address")
    }
    switch address {
    case .built:
      return
    case .gitHub:
      guard GitHubCatalogLocation(serving: source) != nil else {
        throw LiveFailure(step: "address", detail: "expected https://github.com/<owner>/<repository>/tree/<branch>/<folder>/ with the branch in it")
      }
    case .s3(let region, let confirmedHost):
      if let service = S3CatalogLocation.Service(serving: source) {
        guard service.region == region else { throw LiveFailure(step: "address", detail: "the region is not the one this address is signed for") }
        return
      }
      guard let host = components.host?.lowercased(), host == confirmedHost?.lowercased() else {
        throw LiveFailure(
          step: "address",
          detail: "the host is not an Amazon, Google or R2 one; set SHADOW_CATALOG_LIVE_S3_HOST to that host name to confirm that the keys may be sent there")
      }
    }
  }

  private func client(_ credential: CatalogCredential, through transport: (any HTTPStreamingTransport)? = nil) throws -> CatalogClient {
    guard let source = SourceURL(url) else { throw LiveFailure(step: "address", detail: "the address is not one a catalog can have") }
    do {
      return try CatalogClient(source: UUID(), url: source, transport: transport ?? host, credentials: FixedCredentials(credential))
    } catch {
      throw LiveFailure(step: "address", detail: error.code)
    }
  }

  private static func guarded<Value>(_ step: String, _ body: () async throws -> Value) async throws -> Value {
    do {
      return try await body()
    } catch let error as LiveFailure {
      throw error
    } catch let error as CatalogError {
      throw LiveFailure(step: step, detail: label(error))
    } catch {
      throw LiveFailure(step: step, detail: "\(type(of: error))")
    }
  }

  private static func require<Value>(_ value: Value?, _ step: String, _ detail: String) throws -> Value {
    guard let value else { throw LiveFailure(step: step, detail: detail) }
    return value
  }

  private static func hex(of url: URL) async throws -> String {
    try await guarded("hash") { ReadingHash.sha256Hex(try Data(contentsOf: url)) }
  }

  @discardableResult
  func run() async throws -> Outcome {
    try checkAddress()
    let directory = FileManager.default.temporaryDirectory.appending(path: "shadow-catalog-live-\(UUID().uuidString.lowercased())", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: directory) }
    let tap = StatusTap(host)
    let live = try client(credential, through: tap)

    let (index, validator) = try await Self.guarded("index") {
      guard case .fetched(let index, let validator) = try await live.fetchIndex(validator: nil) else { throw LiveFailure(step: "index", detail: "answered 304 to a plain read") }
      return (index, validator)
    }
    let held = try Self.require(validator, "index", "the host sent neither an ETag nor a Last-Modified")
    let reread = try await Self.guarded("index revalidation") { try await live.fetchIndex(validator: held) }
    note("index revalidation: status \(tap.status)")
    if case .fetched = reread { throw LiveFailure(step: "index revalidation", detail: "the host did not answer 304 to a conditional read (status \(tap.status))") }

    let feedPath = try Self.require(index.updates, "feed", "the index lists no updates feed")
    let feedValidator = try await Self.guarded("feed") {
      guard case .fetched(_, let validator) = try await live.fetchUpdates(feedPath, validator: nil) else { throw LiveFailure(step: "feed", detail: "answered 304 to a plain read") }
      return validator
    }
    let heldFeed = try Self.require(feedValidator, "feed", "the host sent neither an ETag nor a Last-Modified")
    let refeed = try await Self.guarded("feed revalidation") { try await live.fetchUpdates(feedPath, validator: heldFeed) }
    note("feed revalidation: status \(tap.status)")
    if case .fetched = refeed { throw LiveFailure(step: "feed revalidation", detail: "the host did not answer 304 to a conditional read (status \(tap.status))") }

    let shardEntry = try Self.require(index.shards.first, "shard", "the index lists no shard")
    let shard = try await Self.guarded("shard") { try await live.fetchShard(shardEntry) }
    let entry = try Self.require(shard.entries.first, "shard", "the first shard lists no novel")
    let manifest = try await Self.guarded("manifest") {
      guard case .fetched(let manifest, _) = try await live.fetchNovelManifest(of: entry, validator: nil) else {
        throw LiveFailure(step: "manifest", detail: "answered 304 to a plain read")
      }
      return manifest
    }
    let listed = try Self.require(manifest.chapters.max { $0.bytes < $1.bytes }, "chapter", "the first novel lists no chapter")
    let file = listed.file
    let kept = try await Self.guarded("chapter") { try await live.fetchFile(file, into: directory.appending(path: "read", directoryHint: .isDirectory)) }
    let intact = try await Self.hex(of: kept) == listed.sha256.hex
    #expect(intact, "the chapter read from the host does not match its listed SHA-256")

    let outcome = try await resume(file, listed: listed, in: directory)
    switch outcome {
    case .honoured: note("Range honoured (206), the file resumed from where it stopped")
    case .restarted: note("Range ignored (200), the file restarted from its start")
    case .answered(let status): note("Range answered with status \(status), the file was fetched again from its start")
    }
    var failures = [LiveFailure?]()
    failures.append(await refuse(missing: live, tap: tap))
    failures.append(await refuseUnknown())
    for probe in probes {
      let error = await CatalogClientTests.error { try await client(probe.credential, through: tap).fetchIndex(validator: nil) }
      note("\(probe.label): status \(tap.status), \(error.map(Self.label) ?? "served")")
    }
    if let failure = failures.compactMap({ $0 }).first { throw failure }
    return outcome
  }

  private func resume(_ file: CatalogFile, listed: NovelManifest.Chapter, in directory: URL) async throws -> Outcome {
    let size = try Self.require(file.bytes, "resume", "the chapter lists no size")
    guard size >= 2 else { throw LiveFailure(step: "resume", detail: "the chapter is too small to stop part-way") }
    let wire = LiveWire(host)
    let downloader = CatalogDownloader(client: try client(credential), transport: wire, directory: directory.appending(path: "resume", directoryHint: .isDirectory))
    wire.cutNextBody(after: size / 2)
    let firstCode = await CatalogClientTests.error { try await downloader.file(file) }?.code
    #expect(firstCode == "catalog.transport", "the first read was meant to stop part-way")
    let resumed = try await Self.guarded("resume") { try await downloader.file(file) }
    let intact = try await Self.hex(of: resumed) == listed.sha256.hex
    #expect(intact, "the resumed file does not match its listed SHA-256")
    let requests = wire.requests
    let sentRange = requests.dropFirst().first?.range ?? false
    #expect(sentRange, "the resuming request must carry Range")
    switch requests.dropFirst().first?.status {
    case 206 where requests.count == 2: return .honoured
    case 200: return .restarted
    default: return .answered(requests.dropFirst().first?.status ?? 0)
    }
  }

  private func refuse(missing live: CatalogClient, tap: StatusTap) async -> LiveFailure? {
    guard let path = CatalogPath("shadow-catalog-live-missing-\(UUID().uuidString.lowercased()).json") else { return LiveFailure(step: "missing file", detail: "no path") }
    let error = await CatalogClientTests.error { try await live.fetchUpdates(path, validator: nil) }
    let described = error.map(Self.label) ?? "catalog.none"
    note("missing file: status \(tap.status), \(described)")
    guard error?.code != "catalog.not_found" else { return nil }
    return LiveFailure(step: "missing file", detail: "expected catalog.not_found, got \(described). \(missingHint)")
  }

  private func refuseUnknown() async -> LiveFailure? {
    let tap = StatusTap(host)
    guard let stranger = try? client(unknownCredential, through: tap) else { return LiveFailure(step: "unknown credential", detail: "no client") }
    let error = await CatalogClientTests.error { try await stranger.fetchIndex(validator: nil) }
    let described = error.map(Self.label) ?? "served"
    note("unknown credential: status \(tap.status), \(described)")
    guard !refusals.contains(error?.code ?? "catalog.served") else { return nil }
    return LiveFailure(step: "unknown credential", detail: "expected one of \(refusals.sorted()), got \(described)")
  }
}

private func madeUp(_ length: Int, from alphabet: String) -> String {
  String((0..<length).compactMap { _ in alphabet.randomElement() })
}

private func setup<Value>(_ step: String, _ body: () throws -> Value) throws -> Value {
  do {
    return try body()
  } catch let failure as LiveFailure {
    throw failure
  } catch let error as S3ConfigurationError {
    throw LiveFailure(step: step, detail: error.code)
  } catch {
    throw LiveFailure(step: step, detail: "\(type(of: error))")
  }
}

private let refusedKeys: Set<String> = ["catalog.key_rejected", "catalog.signature_rejected", "catalog.access_denied", "catalog.unauthorized"]

@Suite(
  "Catalog on live S3 storage", TestTimeLimit.standard,
  .enabled(if: LiveEnvironment.s3, "Set SHADOW_CATALOG_LIVE_S3_URL, _REGION, _ACCESS_KEY_ID and _SECRET_ACCESS_KEY to read a real S3 catalog")
)
struct CatalogLiveS3Tests {
  @Test("should read, revalidate, resume and refuse on a real S3 catalog")
  func shouldReadARealS3Catalog() async throws {
    let region = LiveEnvironment.value("S3_REGION") ?? ""
    let (credential, stranger) = try setup("keys") {
      (
        CatalogCredential.s3(
          try S3Credentials(
            accessKeyID: LiveEnvironment.value("S3_ACCESS_KEY_ID") ?? "", secretAccessKey: LiveEnvironment.value("S3_SECRET_ACCESS_KEY") ?? "",
            sessionToken: LiveEnvironment.value("S3_SESSION_TOKEN")), region: region),
        CatalogCredential.s3(
          try S3Credentials(
            accessKeyID: "AKIA" + madeUp(16, from: "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567"),
            secretAccessKey: madeUp(40, from: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")), region: region)
      )
    }
    try await LiveCheck(
      kind: "s3", address: .s3(region: region, confirmedHost: LiveEnvironment.value("S3_HOST")), url: LiveEnvironment.value("S3_URL") ?? "", credential: credential,
      unknownCredential: stranger, refusals: refusedKeys, missingHint: "S3 answers 403 for a missing file unless the key may list the bucket."
    ).run()
  }
}

@Suite(
  "Catalog on live Cloudflare R2 storage", TestTimeLimit.standard,
  .enabled(if: LiveEnvironment.r2, "Set SHADOW_CATALOG_LIVE_R2_ACCOUNT, _BUCKET, _ACCESS_KEY_ID and _SECRET_ACCESS_KEY to read a real R2 catalog")
)
struct CatalogLiveR2Tests {
  @Test("should read, revalidate, resume and refuse on a real R2 catalog")
  func shouldReadARealR2Catalog() async throws {
    let jurisdiction = LiveEnvironment.value("R2_JURISDICTION").map { S3CatalogLocation.Jurisdiction(rawValue: $0.lowercased()) } ?? .automatic
    guard let jurisdiction else { throw LiveFailure(step: "location", detail: "the jurisdiction is not eu, us or fedramp") }
    let location = try setup("location") {
      try S3CatalogLocation(
        provider: .cloudflare(account: LiveEnvironment.value("R2_ACCOUNT") ?? "", jurisdiction: jurisdiction), bucket: LiveEnvironment.value("R2_BUCKET") ?? "",
        folder: LiveEnvironment.value("R2_FOLDER") ?? "")
    }
    let (credential, wrongLength, unknown) = try setup("keys") {
      (
        CatalogCredential.s3(
          try S3Credentials(accessKeyID: LiveEnvironment.value("R2_ACCESS_KEY_ID") ?? "", secretAccessKey: LiveEnvironment.value("R2_SECRET_ACCESS_KEY") ?? ""),
          region: location.region),
        CatalogCredential.s3(
          try S3Credentials(accessKeyID: "AKIA" + madeUp(16, from: "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567"), secretAccessKey: madeUp(64, from: "abcdef0123456789")),
          region: location.region),
        CatalogCredential.s3(try S3Credentials(accessKeyID: madeUp(32, from: "abcdef0123456789"), secretAccessKey: madeUp(64, from: "abcdef0123456789")), region: location.region)
      )
    }
    try await LiveCheck(
      kind: "r2", address: .built, url: location.url.text, credential: credential, unknownCredential: unknown, refusals: refusedKeys,
      missingHint: "R2 answers a missing file with 404 only when the token may list the bucket.", probes: [("access key of 20 characters", wrongLength)]
    ).run()
  }
}

@Suite(
  "Catalog on a live GitHub repository", TestTimeLimit.standard,
  .enabled(if: LiveEnvironment.gitHub, "Set SHADOW_CATALOG_LIVE_GITHUB_URL and _TOKEN to read a real GitHub catalog")
)
struct CatalogLiveGitHubTests {
  @Test("should read, revalidate, resume and refuse on a real GitHub catalog")
  func shouldReadARealGitHubCatalog() async throws {
    try await LiveCheck(
      kind: "github", address: .gitHub, url: LiveEnvironment.value("GITHUB_URL") ?? "", credential: .bearer(LiveEnvironment.value("GITHUB_TOKEN") ?? ""),
      unknownCredential: .bearer("github_pat_" + madeUp(82, from: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")),
      refusals: ["catalog.token_rejected"], missingHint: "GitHub answers 404 for a missing file of a catalog it can read."
    ).run()
  }
}

private struct Gate: HTTPStreamingTransport, DownloadTransport {
  let inner: any HTTPStreamingTransport & DownloadTransport
  let accepts: @Sendable (URLRequest) -> Bool
  let refusal: (status: Int, body: String)

  static func key(_ keyID: String, _ inner: any HTTPStreamingTransport & DownloadTransport) -> Gate {
    Gate(
      inner: inner, accepts: { $0.value(forHTTPHeaderField: "Authorization")?.contains("Credential=\(keyID)/") == true },
      refusal: (403, "<Error><Code>InvalidAccessKeyId</Code></Error>"))
  }

  static func token(_ token: String, _ inner: any HTTPStreamingTransport & DownloadTransport) -> Gate {
    Gate(inner: inner, accepts: { $0.value(forHTTPHeaderField: "Authorization") == "Bearer \(token)" }, refusal: (401, ""))
  }

  func stream(_ request: URLRequest) async throws -> HTTPStreamingResponse {
    guard accepts(request) else {
      let body = Data(refusal.body.utf8)
      guard let url = request.url, let response = HTTPURLResponse(url: url, statusCode: refusal.status, httpVersion: nil, headerFields: [:]) else { throw URLError(.badURL) }
      return HTTPStreamingResponse(
        response: response,
        body: AsyncThrowingStream {
          $0.yield(body)
          $0.finish()
        })
    }
    return try await inner.stream(request)
  }

  func download(_ request: URLRequest) async throws -> HTTPStreamingResponse { try await stream(request) }
}

private struct RangeRefuser: HTTPStreamingTransport, DownloadTransport {
  let inner: any HTTPStreamingTransport & DownloadTransport
  let status: Int

  func stream(_ request: URLRequest) async throws -> HTTPStreamingResponse {
    guard request.value(forHTTPHeaderField: "Range") != nil, let url = request.url,
      let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: [:])
    else {
      return try await inner.stream(request)
    }
    return HTTPStreamingResponse(response: response, body: AsyncThrowingStream { $0.finish() })
  }

  func download(_ request: URLRequest) async throws -> HTTPStreamingResponse { try await stream(request) }
}

@Suite("Live catalog checks over a fake host", TestTimeLimit.quick)
struct CatalogLiveChecksTests {
  private static let keyID = "AKIAFAKEHOSTKEY00001"

  private static func s3Check(honouringRange: Bool = true, accepts: String = keyID, address: LiveCheck.Address? = nil, wire: ProofWire? = nil) async throws -> LiveCheck.Outcome {
    let site = UpdateSite()
    try site.publish([SiteNovel()])
    let wire = wire ?? ProofWire(site.server) { $0.path(percentEncoded: false).replacing("/library/", with: "") }
    if !honouringRange { wire.ignoreRange() }
    let credential = CatalogCredential.s3(try S3Credentials(accessKeyID: keyID, secretAccessKey: "fakeSecretAccessKey0123456789"), region: "us-east-1")
    let stranger = CatalogCredential.s3(try S3Credentials(accessKeyID: "AKIAMADEUPKEY0000001", secretAccessKey: "madeUpSecret0123456789"), region: "us-east-1")
    return try await LiveCheck(
      kind: "fake", address: address ?? .s3(region: "us-east-1", confirmedHost: "catalog.example.org"), url: CatalogFixtures.base, credential: credential,
      unknownCredential: stranger, refusals: ["catalog.key_rejected"], missingHint: "", probes: [("probe", stranger)], report: { _ in }, host: Gate.key(accepts, wire)
    ).run()
  }

  private static func gitHubCheck(ignoringValidators: Bool = false, address: String = GitHubFront.address, wire: ProofWire? = nil) async throws -> LiveCheck.Outcome {
    let site = UpdateSite()
    try site.publish([SiteNovel()])
    let front = GitHubFront(site.server)
    if ignoringValidators { front.ignoreValidators() }
    let token = "github_pat_\(UUID().uuidString.lowercased())"
    let wire = wire ?? ProofWire(front) { $0.absoluteString }
    return try await LiveCheck(
      kind: "fake", address: .gitHub, url: address, credential: .bearer(token), unknownCredential: .bearer("github_pat_\(UUID().uuidString.lowercased())"),
      refusals: ["catalog.token_rejected"], missingHint: "", report: { _ in }, host: Gate.token(token, wire)
    ).run()
  }

  @Test func shouldReadRevalidateResumeAndRefuseOnAHostThatHonoursRange() async throws {
    #expect(try await Self.s3Check() == .honoured)
    #expect(try await Self.gitHubCheck() == .honoured)
  }

  @Test func shouldReportAHostThatIgnoresRangeAsRestarting() async throws {
    #expect(try await Self.s3Check(honouringRange: false) == .restarted)
  }

  @Test func shouldNameTheStepAndOnlyItsCodeWhenTheHostRefusesTheKey() async throws {
    do {
      _ = try await Self.s3Check(accepts: "AKIAANOTHERKEY0000001")
      Issue.record("a host that refuses every key must fail the check")
    } catch let failure as LiveFailure {
      #expect(failure.description == "index: catalog.key_rejected")
    }
  }

  @Test func shouldFailGitHubWhenItNeverAnswers304() async throws {
    do {
      _ = try await Self.gitHubCheck(ignoringValidators: true)
      Issue.record("a host that ignores validators must fail the check")
    } catch let failure as LiveFailure {
      #expect(failure.description == "index revalidation: the host did not answer 304 to a conditional read (status 200)")
    }
  }

  @Test(arguments: [
    "https://github.com/me/my-novels", "https://www.github.com/me/my-novels/tree/main/library/", "https://githb.com/me/my-novels/tree/main/library/",
    "http://github.com/me/my-novels/tree/main/library/",
  ])
  func shouldSendNothingToAnAddressThatIsNotAGitHubCatalog(_ address: String) async throws {
    let wire = ProofWire(CatalogServer()) { $0.absoluteString }
    do {
      _ = try await Self.gitHubCheck(address: address, wire: wire)
      Issue.record("an address that is not a GitHub catalog must fail the check")
    } catch let failure as LiveFailure {
      #expect(failure.step == "address")
      #expect(!failure.description.contains("me/my-novels") && !failure.description.contains("githb"))
    }
    #expect(wire.entries.isEmpty)
  }

  @Test func shouldSendNothingToAnS3AddressWhoseRegionOrHostIsNotConfirmed() async throws {
    let cases: [(String, LiveCheck.Address)] = [
      ("https://novels.s3.eu-west-1.amazonaws.com/reader/", .s3(region: "us-east-1", confirmedHost: nil)),
      ("https://novels.s3.eu-west-1.amazonaws.com.evil.example/reader/", .s3(region: "eu-west-1", confirmedHost: nil)),
      ("https://catalog.example.org/library/", .s3(region: "us-east-1", confirmedHost: nil)),
      ("https://catalog.example.org/library/", .s3(region: "us-east-1", confirmedHost: "other.example.org")),
      ("http://catalog.example.org/library/", .s3(region: "us-east-1", confirmedHost: "catalog.example.org")),
    ]
    for (url, address) in cases {
      let wire = ProofWire(CatalogServer()) { $0.absoluteString }
      let credential = CatalogCredential.s3(try S3Credentials(accessKeyID: Self.keyID, secretAccessKey: "fakeSecretAccessKey0123456789"), region: "us-east-1")
      let check = LiveCheck(
        kind: "fake", address: address, url: url, credential: credential, unknownCredential: credential, refusals: [], missingHint: "", report: { _ in }, host: wire)
      do {
        try await check.run()
        Issue.record("an address that is not confirmed must fail the check")
      } catch let failure as LiveFailure {
        #expect(failure.step == "address")
      }
      #expect(wire.entries.isEmpty)
    }
  }

  @Test(arguments: [416, 206]) func shouldOnlyReportAStatusThatRangeAnswersWithAndFailNothing(_ status: Int) async throws {
    let site = UpdateSite()
    try site.publish([SiteNovel()])
    let credential = CatalogCredential.s3(try S3Credentials(accessKeyID: Self.keyID, secretAccessKey: "fakeSecretAccessKey0123456789"), region: "us-east-1")
    let stranger = CatalogCredential.s3(try S3Credentials(accessKeyID: "AKIAMADEUPKEY0000001", secretAccessKey: "madeUpSecret0123456789"), region: "us-east-1")
    let lines = Mutex([String]())
    let host = RangeRefuser(inner: Gate.key(Self.keyID, ProofWire(site.server) { $0.path(percentEncoded: false) }), status: status)
    let outcome = try await LiveCheck(
      kind: "fake", address: .s3(region: "us-east-1", confirmedHost: "catalog.example.org"), url: CatalogFixtures.base, credential: credential, unknownCredential: stranger,
      refusals: ["catalog.key_rejected"], missingHint: "", report: { line in lines.withLock { $0.append(line) } }, host: host
    ).run()
    #expect(outcome == .answered(status))
    #expect(lines.withLock { $0 }.contains { $0.contains("Range answered with status \(status)") })
  }

  @Test func shouldPrintEveryProbeEvenWhenAnEarlierCheckFailed() async throws {
    let site = UpdateSite()
    try site.publish([SiteNovel()])
    let lines = Mutex([String]())
    let accepted = CatalogCredential.s3(try S3Credentials(accessKeyID: Self.keyID, secretAccessKey: "fakeSecretAccessKey0123456789"), region: "us-east-1")
    let check = LiveCheck(
      kind: "fake", address: .s3(region: "us-east-1", confirmedHost: "catalog.example.org"), url: CatalogFixtures.base, credential: accepted, unknownCredential: accepted,
      refusals: ["catalog.key_rejected"], missingHint: "", probes: [("first probe", accepted), ("second probe", accepted)], report: { line in lines.withLock { $0.append(line) } },
      host: Gate.key(Self.keyID, ProofWire(site.server) { $0.path(percentEncoded: false).replacing("/library/", with: "") }))
    do {
      try await check.run()
      Issue.record("a host that serves an unknown key must fail the check")
    } catch let failure as LiveFailure {
      #expect(failure.step == "unknown credential")
    }
    let printed = lines.withLock { $0 }
    #expect(printed.contains { $0.contains("first probe") } && printed.contains { $0.contains("second probe") })
  }
}
