import Foundation
import ShadowNetworking
import ShadowSyncS3
import ShadowTestSupport
import Testing

@testable import ReaderCore

@Suite("GitHub catalogs", TestTimeLimit.standard)
struct GitHubCatalogTests {
  private typealias F = CatalogFixtures

  private static let token = "github_pat_11ABC_s3cr3t"
  private static let instant = Date(timeIntervalSince1970: 1_796_600_000)

  private static func requester(_ credentials: (any CatalogCredentials)? = FixedCredentials(token: token), uptime: ManualUptime = ManualUptime()) throws -> CatalogRequester {
    var requester = try F.client(ScriptedTransport(), url: GitHubFront.address, credentials: credentials, clock: { instant }).requester
    requester.pacer = uptime.pacer()
    return requester
  }

  private static func client(
    _ front: any HTTPStreamingTransport, _ credentials: (any CatalogCredentials)? = FixedCredentials(token: token), uptime: ManualUptime = ManualUptime()
  ) throws -> CatalogClient {
    try CatalogClient(requester: requester(credentials, uptime: uptime), transport: front)
  }

  private static func indexFailure(_ answer: GitHubFront.Answer) async throws -> CatalogError? {
    let front = GitHubFront()
    front.answer("index.json", answer)
    return await CatalogClientTests.error { try await client(front).fetchIndex(validator: nil) }
  }

  @Test func shouldAskTheContentsAPIForRawFilesWithTheTokenAndConditionalHeaders() async throws {
    let server = CatalogServer()
    server.serve("index.json", try F.index([]), etag: "W/\"i1\"")
    let front = GitHubFront(server)
    let client = try Self.client(front)
    guard case .fetched(_, let validator) = try await client.fetchIndex(validator: nil) else {
      Issue.record("the first fetch reads the index")
      return
    }
    #expect(try await client.fetchIndex(validator: validator) == .notModified)
    let first = try #require(front.requests.first)
    #expect(first.url?.absoluteString == GitHubFront.contents + "index.json?ref=main")
    #expect(
      first.allHTTPHeaderFields == [
        "User-Agent": "novel-catalog", "Accept-Language": "en", "Accept-Encoding": "identity", "Accept": "application/vnd.github.raw+json",
        "X-GitHub-Api-Version": "2026-03-10", "Authorization": "Bearer \(Self.token)",
      ])
    #expect(front.requests.last?.value(forHTTPHeaderField: "If-None-Match") == "W/\"i1\"")
  }

  @Test func shouldSendNothingWithoutATokenOfItsOwnKind() async throws {
    let keys = CatalogCredential.s3(try S3Credentials(accessKeyID: "AKIAIOSFODNN7EXAMPLE", secretAccessKey: "wJalrXUtnFEMI"), region: "auto")
    for credentials: FixedCredentials? in [nil, FixedCredentials(nil), FixedCredentials(keys)] {
      let front = GitHubFront()
      #expect(await CatalogClientTests.error { try await Self.client(front, credentials).fetchIndex(validator: nil) }?.code == "catalog.token_missing")
      #expect(front.requests.isEmpty)
    }
  }

  @Test func shouldNameEachRefusal() async throws {
    let cases: [(Int, [String: String], String)] = [
      (401, [:], "catalog.token_rejected"), (403, ["x-ratelimit-remaining": "4999"], "catalog.repository_refused"), (404, [:], "catalog.repository_not_found"),
      (410, [:], "catalog.unexpected_status"), (400, [:], "catalog.unexpected_status"), (500, [:], "catalog.unavailable"), (301, [:], "catalog.repository_moved"),
    ]
    for (status, headers, code) in cases {
      let error = try #require(try await Self.indexFailure(.init(status: status, headers: headers)))
      #expect(error.code == code, "\(status)")
      #expect(UpdateError(error).holdsBackCheck, "\(status)")
      #expect(!UpdateError(error).isGone, "\(status)")
      #expect(!"\(error) \(error.errorDescription ?? "")".contains(Self.token))
    }
    #expect(UpdateError(.tokenMissing).holdsBackCheck)
  }

  @Test func shouldReadWhenALimitEnds() async throws {
    let reset = "\(Int(Self.instant.timeIntervalSince1970) + 600)"
    let cases: [([String: String], Duration)] = [
      (["Retry-After": "30"], .seconds(30)), (["X-RateLimit-Remaining": "0", "X-RateLimit-Reset": reset], .seconds(600)),
      (["Retry-After": "90", "X-RateLimit-Remaining": "0", "X-RateLimit-Reset": reset], .seconds(90)), (["X-RateLimit-Remaining": "0"], .seconds(60)),
      (["X-RateLimit-Remaining": "0", "X-RateLimit-Reset": "1"], .seconds(60)), (["X-RateLimit-Remaining": "0", "X-RateLimit-Reset": "1e300"], .seconds(3_600)),
      (["X-RateLimit-Remaining": "0", "X-RateLimit-Reset": "nan"], .seconds(60)),
    ]
    for status in [403, 429] {
      for (headers, wait) in cases {
        guard case .unavailable(status, wait)? = try await Self.indexFailure(.init(status: status, headers: headers)) else {
          Issue.record("\(status) \(headers)")
          continue
        }
      }
    }
    guard case .unavailable(429, .seconds(60))? = try await Self.indexFailure(.init(status: 429)) else {
      Issue.record("a 429 that names no time waits a minute")
      return
    }
  }

  @Test func shouldSendNothingMoreWithALimitedTokenUntilTheLimitEnds() async throws {
    let server = CatalogServer()
    server.serve("index.json", try F.index([]))
    let front = GitHubFront(server)
    let uptime = ManualUptime()
    let requester = try Self.requester(uptime: uptime)
    let client = CatalogClient(requester: requester, transport: front)
    front.answer("index.json", .init(status: 403, headers: ["Retry-After": "120"]))
    #expect(await CatalogClientTests.error { try await client.fetchIndex(validator: nil) }?.code == "catalog.unavailable")
    front.answer("index.json", nil)
    uptime.advance(by: .seconds(20))
    guard case .unavailable(403, .seconds(100))? = await CatalogClientTests.error({ try await client.fetchIndex(validator: nil) }) else {
      Issue.record("the limit still holds")
      return
    }
    #expect(front.requests.count == 1)

    var other = CatalogRequester(source: F.source, origin: requester.origin, credentials: FixedCredentials(token: "another-account"), clock: { Self.instant })
    other.pacer = requester.pacer
    #expect(try await CatalogClient(requester: other, transport: front).fetchIndex(validator: nil).value != nil)
    uptime.advance(by: .seconds(100))
    #expect(try await client.fetchIndex(validator: nil).value != nil)
  }

  @Test func shouldNotKeepSendingATokenGitHubRejected() async throws {
    let front = GitHubFront()
    let uptime = ManualUptime()
    let client = try Self.client(front, uptime: uptime)
    front.answerEverything(.init(status: 401))
    for _ in 0..<3 { #expect(await CatalogClientTests.error { try await client.fetchIndex(validator: nil) }?.code == "catalog.token_rejected") }
    #expect(front.requests.count == 1)
    uptime.advance(by: GitHubRefusal.minimumWait)
    _ = await CatalogClientTests.error { try await client.fetchIndex(validator: nil) }
    #expect(front.requests.count == 2)
  }

  @Test func shouldStopABatchAfterTheRequestsInFlightWhenA403NamesNoLimit() async throws {
    let directory = try ReaderStoreFixture.temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let front = GitHubFront()
    front.answerEverything(.init(status: 403, headers: ["x-ratelimit-remaining": "4999"]))
    let downloader = CatalogDownloader(client: try Self.client(front), transport: front, directory: directory)
    let files = try (0..<1_000).map { number in
      CatalogFile(path: try F.path("n/\(number).md"), bytes: 10, sha256: try F.digest(of: Data("\(number)".utf8)))
    }
    var codes = [String]()
    for await event in downloader.download(files) { if case .failed(_, let error) = event { codes.append(error.code) } }
    #expect(codes.count == files.count)
    #expect(Set(codes) == ["catalog.repository_refused"])
    #expect(front.requests.count <= CatalogDownloader.concurrency)
  }

  @Test func shouldAskGitHubAgainForTheIndexSoACorrectedTokenWorksAtOnce() async throws {
    let directory = try ReaderStoreFixture.temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let server = CatalogServer()
    server.serve("index.json", try F.index([]), etag: "\"i1\"")
    let front = GitHubFront(server)
    let uptime = ManualUptime()
    let client = try Self.client(front, uptime: uptime)
    let file = CatalogFile(path: try F.path("n/1.md"), bytes: 4, sha256: try F.digest(of: Data("tide".utf8)))
    server.serve(file.path.text, Data("tide".utf8))
    let refused = "catalog.repository_refused"
    front.answerEverything(.init(status: 403))
    #expect(await CatalogClientTests.error { try await client.fetchFile(file, into: directory) }?.code == refused)
    #expect(await CatalogClientTests.error { try await client.fetchIndex(validator: nil) }?.code == refused)
    #expect(front.paths() == [file.path.text, "index.json"])

    front.answerEverything(nil)
    #expect(await CatalogClientTests.error { try await client.fetchFile(file, into: directory) }?.code == refused)
    #expect(front.requests.count == 2)
    front.answer("index.json", .init(status: 503))
    _ = await CatalogClientTests.error { try await client.fetchIndex(validator: nil) }
    #expect(await CatalogClientTests.error { try await client.fetchFile(file, into: directory) }?.code == refused)
    front.answer("index.json", nil)
    #expect(try await client.fetchIndex(validator: CatalogValidator(etag: "\"i1\"", lastModified: nil)) == .notModified)
    #expect(try Data(contentsOf: try await client.fetchFile(file, into: directory)) == Data("tide".utf8))
  }

  @Test func shouldLetGoOfARefusalAfterAMinuteAndNeverHoldAnotherRepositoryWithTheToken() async throws {
    let uptime = ManualUptime()
    let pacer = uptime.pacer()
    let mine = try CatalogOrigin(try F.sourceURL(GitHubFront.address)).base
    let other = try CatalogOrigin(try F.sourceURL("https://github.com/ines/essays/tree/main/")).base
    await pacer.hold(token: "t", to: mine, after: .repositoryRefused)
    try await pacer.admit(token: "t", to: other, isIndex: false)
    await #expect(throws: CatalogError.self) { try await pacer.admit(token: "t", to: mine, isIndex: false) }
    uptime.advance(by: GitHubRefusal.minimumWait)
    try await pacer.admit(token: "t", to: mine, isIndex: false)
    await pacer.hold(token: "t", to: mine, after: .tokenRejected)
    await #expect(throws: CatalogError.self) { try await pacer.admit(token: "t", to: other, isIndex: true) }
  }

  @Test func shouldTellAMissingFileFromAMissingRepository() async throws {
    let front = GitHubFront()
    let path = try F.path("novels/3f1c/novel.json")
    let error = await CatalogClientTests.error { try await Self.client(front).fetchNovelManifest(try ReaderStoreFixture.novel(), at: path, validator: nil) }
    #expect(error?.code == "catalog.not_found")
    #expect(error.map { UpdateError($0).isGone } == true)
    front.answerEverything(.init(status: 410))
    let retired = await CatalogClientTests.error { try await Self.client(front).fetchNovelManifest(try ReaderStoreFixture.novel(), at: path, validator: nil) }
    #expect(retired.map { UpdateError($0).isGone } == false)
  }

  @Test func shouldNeverFollowARedirectOutOfTheRepositoryFolderOrBranch() async throws {
    let moved = [
      "https://api.github.com/repositories/42/contents/library/index.json?ref=main", "https://evil.example/index.json", GitHubFront.contents + "index.json?ref=other",
      GitHubFront.contents + "index.json", "/repos/ines/novels/contents/index.json?ref=main",
    ]
    for location in moved {
      for (status, code) in [(301, "catalog.repository_moved"), (308, "catalog.repository_moved"), (302, "catalog.cross_origin_redirect"), (307, "catalog.cross_origin_redirect")] {
        let front = GitHubFront()
        front.answer("index.json", .init(status: status, headers: ["Location": location]))
        #expect(await CatalogClientTests.error { try await Self.client(front).fetchIndex(validator: nil) }?.code == code, "\(status) \(location)")
        #expect(front.requests.count == 1 && front.strays.isEmpty, "\(location)")
      }
    }
  }

  @Test func shouldFollowARedirectThatStaysInTheFolderAtTheBranch() async throws {
    let server = CatalogServer()
    server.serve("v2/index.json", try F.index([]))
    let front = GitHubFront(server)
    front.answer("index.json", .init(status: 302, headers: ["Location": GitHubFront.contents + "v2/index.json?ref=main"]))
    #expect(try await Self.client(front).fetchIndex(validator: nil).value != nil)
    #expect(front.paths() == ["index.json", "v2/index.json"])
    #expect(front.requests.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == "Bearer \(Self.token)" })
  }

  @Test func shouldRefuseAnAnswerATransportFetchedFromAnotherRepository() async throws {
    let elsewhere = ScriptedTransport(body: try F.index([]), url: URL(string: "https://api.github.com/repositories/42/contents/library/index.json?ref=main"))
    #expect(await CatalogClientTests.error { try await Self.client(elsewhere).fetchIndex(validator: nil) }?.code == "catalog.cross_origin_redirect")
  }

  @Test(arguments: [true, false]) func shouldResumeADownloadWhetherOrNotRangesAreHonored(_ honoursRange: Bool) async throws {
    let directory = try ReaderStoreFixture.temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let server = RangeServer()
    let downloader = CatalogDownloader(client: try Self.client(ScriptedTransport(status: 500)), transport: GitHubDownloads(server: server), directory: directory)
    let data = Data((0..<10_000).map { UInt8(truncatingIfNeeded: $0) })
    let file = CatalogFile(path: try F.path("big.md"), bytes: data.count, sha256: try F.digest(of: data))
    server.serve(file.path.text, .init(data: data, honoursRange: honoursRange, failAfter: 4_096))
    #expect(await CatalogClientTests.error { try await downloader.file(file) }?.code == "catalog.transport")
    server.serve(file.path.text, .init(data: data, honoursRange: honoursRange))
    #expect(try Data(contentsOf: try await downloader.file(file)) == data)
    let resumed = try #require(server.requests.last)
    #expect(resumed.value(forHTTPHeaderField: "Range") == "bytes=4096-")
    #expect(resumed.value(forHTTPHeaderField: "Accept") == "application/vnd.github.raw+json")
  }

  @Test func shouldRefuseAFileGitHubCannotServeBeforeAskingForIt() async throws {
    let directory = try ReaderStoreFixture.temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let front = GitHubFront()
    let downloader = CatalogDownloader(client: try Self.client(front), transport: front, directory: directory)
    for (bytes, code, requests) in [(100_000_001, "catalog.too_large", 0), (100_000_000, "catalog.not_found", 1)] {
      let bundle = CatalogFile(path: try F.path("n.shadownovel"), bytes: bytes, sha256: try ReaderStoreFixture.hash("a"), maximumBytes: CatalogLimits.bundleBytes)
      #expect(await CatalogClientTests.error { try await downloader.file(bundle) }?.code == code)
      #expect(front.requests.count == requests)
    }
  }
}

/// Serves a GitHub catalog's downloads from a ``RangeServer``, which knows the sample catalog's paths only.
private struct GitHubDownloads: DownloadTransport {
  let server: RangeServer

  func download(_ request: URLRequest) async throws -> HTTPStreamingResponse {
    guard let url = request.url, url.query() == "ref=main", url.host() == "api.github.com" else { throw URLError(.badURL) }
    var forwarded = request
    forwarded.url = URL(string: CatalogFixtures.base + url.absoluteString.dropFirst(GitHubFront.contents.count).dropLast("?ref=main".count))
    let answered = try await server.download(forwarded)
    guard
      let response = HTTPURLResponse(
        url: url, statusCode: answered.response.statusCode, httpVersion: "HTTP/1.1", headerFields: answered.response.allHeaderFields as? [String: String])
    else { throw URLError(.badURL) }
    return HTTPStreamingResponse(response: response, body: answered.body)
  }
}
