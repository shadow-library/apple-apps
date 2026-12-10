import Foundation
import ShadowKeychain
import ShadowNetworking
import ShadowSyncS3
import Synchronization
import Testing

@testable import ReaderCore

@Suite("Catalog S3 errors", TestTimeLimit.standard)
struct CatalogS3ErrorTests {
  private typealias F = CatalogFixtures

  private static let keyID = "AKIAIOSFODNN7EXAMPLE"
  private static let secret = "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY"

  private static func keys() throws -> FixedCredentials {
    FixedCredentials(.s3(try S3Credentials(accessKeyID: keyID, secretAccessKey: secret), region: "us-east-1"))
  }

  private static func xml(_ code: String, message: String = "denied") -> Data {
    Data("<?xml version=\"1.0\" encoding=\"UTF-8\"?><Error><Code>\(code)</Code><Message>\(message)</Message></Error>".utf8)
  }

  private static func failure(
    _ transport: any HTTPStreamingTransport, credentials: (any CatalogCredentials)? = nil,
    _ operation: (CatalogClient) async throws -> Void = { try await $0.fetchIndex(validator: nil) }
  ) async throws -> CatalogError? {
    let client = try F.client(transport, credentials: credentials)
    return await CatalogClientTests.error { try await operation(client) }
  }

  private static func server(status: Int, body: Data, headers: [String: String] = [:]) -> CatalogServer {
    let server = CatalogServer()
    server.serve(raw: "catalog.example.org/library/index.json", .init(status: status, body: body, headers: headers))
    return server
  }

  @Test func shouldNameEachRefusalByItsCode() async throws {
    let cases: [(Int, String, String)] = [
      (403, "InvalidAccessKeyId", "catalog.key_rejected"), (403, "ExpiredToken", "catalog.key_rejected"), (400, "InvalidToken", "catalog.key_rejected"),
      (403, "SignatureDoesNotMatch", "catalog.signature_rejected"), (403, "AccessDenied", "catalog.access_denied"),
      (400, "AuthorizationHeaderMalformed", "catalog.wrong_region"), (301, "PermanentRedirect", "catalog.wrong_region"),
      (403, "RequestTimeTooSkewed", "catalog.clock_skew"), (503, "SlowDown", "catalog.unavailable"), (404, "NoSuchBucket", "catalog.bucket_not_found"),
      (401, "Unauthorized", "catalog.key_rejected"), (403, "InvalidSecurity", "catalog.key_rejected"), (400, "InvalidAuthentication", "catalog.key_rejected"),
      (401, "InvalidAuthentication", "catalog.key_rejected"), (400, "InvalidArgument", "catalog.unauthorized"), (400, "InvalidAccessKeyId", "catalog.key_rejected"),
      (404, "NoSuchKey", "catalog.not_found"), (500, "InternalError", "catalog.unavailable"), (403, "SomethingNew", "catalog.unauthorized"),
    ]
    for (status, code, expected) in cases {
      let error = try await Self.failure(Self.server(status: status, body: Self.xml(code)), credentials: try Self.keys())
      #expect(error?.code == expected, "\(status) \(code)")
    }
  }

  @Test func shouldKeepAMissingFileADistinctErrorFromADeniedOne() async throws {
    let missing = try await Self.failure(Self.server(status: 404, body: Self.xml("NoSuchKey")), credentials: try Self.keys())
    #expect(missing?.code == "catalog.not_found")
    let denied = try await Self.failure(Self.server(status: 403, body: Self.xml("AccessDenied")), credentials: try Self.keys())
    #expect(denied?.code == "catalog.access_denied")
    let noBucket = try await Self.failure(Self.server(status: 404, body: Self.xml("NoSuchBucket")), credentials: try Self.keys())
    #expect(noBucket?.code == "catalog.bucket_not_found")
    #expect(UpdateError.catalog(.accessDenied).holdsBackCheck)
  }

  @Test func shouldHoldBackAnUpdateCheckForEveryCredentialRegionClockAndThrottlingError() {
    let errors: [CatalogError] = [
      .keyRejected, .signatureRejected, .accessDenied, .wrongRegion, .clockSkew, .unauthorized(status: 403), .unavailable(status: 503, retryAfter: .seconds(3)),
      .invalidToken, .credentials(.decoding("unreadable")), .bucketNotFound, .unauthorized(status: 400),
    ]
    for error in errors { #expect(UpdateError.catalog(error).holdsBackCheck, "\(error.code)") }
    #expect(UpdateError(.keyRejected).code == "catalog.key_rejected")
  }

  @Test func shouldReadThrottlingRetryTimeFromTheHeader() async throws {
    for (status, code) in [(503, "SlowDown"), (400, "SlowDown"), (429, "TooManyRequests")] {
      let error = try await Self.failure(Self.server(status: status, body: Self.xml(code), headers: ["Retry-After": "7"]), credentials: try Self.keys())
      guard case .unavailable(let reported, let retryAfter)? = error else {
        Issue.record("\(status) \(String(describing: error))")
        continue
      }
      #expect(reported == status)
      #expect(retryAfter == .seconds(7))
    }
    let plain = try await Self.failure(Self.server(status: 503, body: Data()), credentials: try Self.keys())
    #expect(plain?.code == "catalog.unavailable")
  }

  @Test func shouldReadAWrongRegionRedirectWithoutALocation() async throws {
    let withBody = try await Self.failure(Self.server(status: 301, body: Self.xml("PermanentRedirect")), credentials: try Self.keys())
    #expect(withBody?.code == "catalog.wrong_region")
    let byHeader = try await Self.failure(Self.server(status: 301, body: Data(), headers: ["x-amz-bucket-region": "eu-west-1"]), credentials: try Self.keys())
    #expect(byHeader?.code == "catalog.wrong_region")
    let neither = try await Self.failure(Self.server(status: 301, body: Data()), credentials: try Self.keys())
    #expect(neither?.code == "catalog.unexpected_status")
  }

  @Test func shouldReportWrongRegionForARedirectOutsideTheOriginOnlyWhenTheResponseSaysSo() async throws {
    let location = ["Location": "https://bucket.s3.eu-west-1.amazonaws.com/library/index.json"]
    let regional = try await Self.failure(Self.server(status: 301, body: Self.xml("PermanentRedirect"), headers: location), credentials: try Self.keys())
    #expect(regional?.code == "catalog.wrong_region")
    let byHeader = try await Self.failure(
      Self.server(status: 301, body: Data(), headers: location.merging(["x-amz-bucket-region": "eu-west-1"]) { $1 }), credentials: try Self.keys())
    #expect(byHeader?.code == "catalog.wrong_region")
    for body in [Data(), Self.xml("AccessDenied"), Data("<html/>".utf8)] {
      let server = Self.server(status: 301, body: body, headers: location)
      #expect(try await Self.failure(server, credentials: try Self.keys())?.code == "catalog.cross_origin_redirect")
      #expect(server.requests.count == 1)
    }
  }

  @Test func shouldFollowARedirectInsideTheOriginAndReadTheRefusalOfTheLastHop() async throws {
    let server = CatalogServer()
    server.serve(raw: "catalog.example.org/library/index.json", .init(status: 301, body: Self.xml("PermanentRedirect"), headers: ["Location": "/library/v2/index.json"]))
    server.serve(raw: "catalog.example.org/library/v2/index.json", .init(status: 403, body: Self.xml("SignatureDoesNotMatch")))
    #expect(try await Self.failure(server, credentials: try Self.keys())?.code == "catalog.signature_rejected")
    #expect(server.requests.count == 2)
  }

  @Test func shouldNeverReadTheBodyOfAPublicOrBearerCatalogsRefusal() async throws {
    for credentials: FixedCredentials? in [nil, FixedCredentials(token: "t0ken")] {
      for status in [301, 400, 403, 404, 503] {
        let server = Self.server(status: status, body: Self.xml("SignatureDoesNotMatch"))
        let error = try await Self.failure(server, credentials: credentials)
        #expect(server.consumed == 0, "\(status)")
        #expect(error?.code != "catalog.signature_rejected", "\(status)")
        if status == 400 { #expect(error?.code == "catalog.unexpected_status") }
      }
    }
    let server = Self.server(status: 403, body: Self.xml("SignatureDoesNotMatch"))
    _ = try await Self.failure(server, credentials: try Self.keys())
    #expect(server.consumed > 0)
  }

  @Test func shouldReadNoMoreThanTheBoundFromAHugeBody() async throws {
    let huge = Self.xml("SignatureDoesNotMatch", message: String(repeating: "a", count: 10 << 20))
    let streamed = Self.server(status: 403, body: huge)
    #expect(try await Self.failure(streamed, credentials: try Self.keys())?.code == "catalog.unauthorized")
    #expect(streamed.consumed <= (64 << 10) + CatalogServer.chunkSize)
    let declared = Self.server(status: 403, body: huge, headers: ["Content-Length": "\(huge.count)"])
    #expect(try await Self.failure(declared, credentials: try Self.keys())?.code == "catalog.unauthorized")
    #expect(declared.consumed == 0)
    let declaredBadRequest = Self.server(status: 400, body: huge, headers: ["Content-Length": "\(huge.count)"])
    #expect(try await Self.failure(declaredBadRequest, credentials: try Self.keys())?.code == "catalog.unauthorized")
  }

  @Test func shouldFallBackToTheStatusForABodyThatIsNotAnS3Error() async throws {
    let bodies = [
      Data("<html><body>Forbidden</body></html>".utf8), Data("<Error><Code>SignatureDoesNotMatch".utf8), Data([0xFF, 0xFE, 0x00, 0x3C]), Data(),
      Data("<!DOCTYPE Error [<!ENTITY a \"&b;&b;\"><!ENTITY b \"&c;&c;\"><!ENTITY c \"xxxxxxxx\">]><Error><Code>&a;</Code></Error>".utf8),
      Data("<!DOCTYPE Error [<!ENTITY x SYSTEM \"file:///etc/passwd\">]><Error><Code>&x;</Code></Error>".utf8),
    ]
    for body in bodies {
      #expect(try await Self.failure(Self.server(status: 403, body: body), credentials: try Self.keys())?.code == "catalog.unauthorized")
      #expect(try await Self.failure(Self.server(status: 503, body: body), credentials: try Self.keys())?.code == "catalog.unavailable")
      #expect(try await Self.failure(Self.server(status: 400, body: body), credentials: try Self.keys())?.code == "catalog.unauthorized")
    }
  }

  @Test func shouldNeverCarryServerTextOrKeysIntoAnError() async throws {
    let message = "request for \(Self.keyID) signed with \(Self.secret) failed at host-secret.internal"
    for code in ["InvalidAccessKeyId", "SignatureDoesNotMatch", "AccessDenied", "AuthorizationHeaderMalformed", "RequestTimeTooSkewed", "SlowDown"] {
      let error = try #require(try await Self.failure(Self.server(status: 403, body: Self.xml(code, message: message)), credentials: try Self.keys()))
      for text in [error.errorDescription ?? "", error.code, "\(error)", String(reflecting: error)] {
        for secret in [Self.keyID, Self.secret, "host-secret.internal"] { #expect(!text.contains(secret), "\(code)") }
      }
    }
  }

  @Test func shouldGiveUpOnAStalledBodyAndFallBackToTheStatus() async throws {
    for (status, expected) in [(403, "catalog.unauthorized"), (400, "catalog.unauthorized"), (503, "catalog.unavailable")] {
      let transport = StalledTransport(status: status)
      var requester = try F.client(transport, credentials: try Self.keys()).requester
      requester.refusalDeadline = .milliseconds(100)
      let url = requester.origin.index
      let code: String?
      do {
        let (_, response) = try await requester.fetch(url, document: .index, maximumBytes: 1_000, through: transport)
        code = CatalogRequester.failure(of: response, document: .index)?.code
      } catch {
        code = error.code
      }
      #expect(code == expected, "\(status)")
      #expect(transport.terminated, "\(status)")
    }
  }

  @Test func shouldStopReadingARefusalWhenCancelled() async throws {
    let transport = StalledTransport(status: 403)
    let client = try F.client(transport, credentials: try Self.keys())
    let task = Task { await CatalogClientTests.error { try await client.fetchIndex(validator: nil) } }
    try await Task.sleep(for: .milliseconds(200))
    let started = ContinuousClock.now
    task.cancel()
    #expect(await task.value?.code == "catalog.cancelled")
    #expect(ContinuousClock.now - started < .seconds(3))
    #expect(transport.terminated)
  }

  @Test func shouldReadTheRefusalOfADownload() async throws {
    let directory = try ReaderStoreFixture.temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let client = try F.client(ScriptedTransport(status: 500), credentials: try Self.keys())
    let data = Data(repeating: 0x61, count: 100)
    let file = CatalogFile(path: try F.path("big.md"), bytes: data.count, sha256: try F.digest(of: data))
    for (status, code, expected) in [
      (403, "SignatureDoesNotMatch", "catalog.signature_rejected"), (400, "AuthorizationHeaderMalformed", "catalog.wrong_region"),
      (403, "AccessDenied", "catalog.access_denied"), (404, "NoSuchKey", "catalog.not_found"), (503, "SlowDown", "catalog.unavailable"),
    ] {
      let downloader = CatalogDownloader(client: client, transport: ScriptedTransport(status: status, body: Self.xml(code)), directory: directory)
      #expect(await CatalogClientTests.error { try await downloader.file(file) }?.code == expected, "\(code)")
    }
  }

  @Test func shouldDownloadWithKeysWhenNothingIsRefused() async throws {
    let directory = try ReaderStoreFixture.temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let client = try F.client(ScriptedTransport(status: 500), credentials: try Self.keys())
    let data = Data(repeating: 0x61, count: 100)
    let file = CatalogFile(path: try F.path("big.md"), bytes: data.count, sha256: try F.digest(of: data))
    let downloader = CatalogDownloader(client: client, transport: ScriptedTransport(status: 200, body: data), directory: directory)
    #expect(try Data(contentsOf: try await downloader.file(file)) == data)
  }
}

private final class StalledTransport: HTTPStreamingTransport {
  private let status: Int
  private let ended = Mutex(false)

  init(status: Int) {
    self.status = status
  }

  var terminated: Bool { ended.withLock { $0 } }

  func stream(_ request: URLRequest) async throws -> HTTPStreamingResponse {
    guard let url = request.url, let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: [:]) else { throw URLError(.badURL) }
    let body = AsyncThrowingStream<Data, any Error> { continuation in
      continuation.onTermination = { [self] _ in ended.withLock { $0 = true } }
    }
    return HTTPStreamingResponse(response: response, body: body)
  }
}
