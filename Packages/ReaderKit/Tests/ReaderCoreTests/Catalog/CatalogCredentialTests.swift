import Foundation
import ShadowKeychain
import ShadowSyncS3
import ShadowTestSupport
import Synchronization
import Testing

@testable import ReaderCore

@Suite("CatalogCredential", TestTimeLimit.quick)
struct CatalogCredentialTests {
  private typealias F = CatalogFixtures

  private static let instant = Date(timeIntervalSince1970: 1_369_353_600)
  private static let keyID = "AKIAIOSFODNN7EXAMPLE"
  private static let secret = "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY"
  private static let sessionToken = "FQoGZXIvYXdzEXAMPLE"
  private static let conditional = CatalogValidator(etag: "\"i1\"", lastModified: "Fri, 24 May 2013 00:00:00 GMT")

  private static func s3(sessionToken: String? = nil, region: String = "us-east-1") throws -> CatalogCredential {
    .s3(try S3Credentials(accessKeyID: keyID, secretAccessKey: secret, sessionToken: sessionToken), region: region)
  }

  private static func signature(of url: URL?, range: String? = nil, at date: Date) throws -> String? {
    var request = URLRequest(url: try #require(url))
    request.setValue(range, forHTTPHeaderField: "Range")
    let signer = try S3RequestSigner(credentials: S3Credentials(accessKeyID: keyID, secretAccessKey: secret), region: "us-east-1")
    return signer.sign(request, at: date).value(forHTTPHeaderField: "Authorization")
  }

  private static func authorization(of request: URLRequest) -> String? { request.value(forHTTPHeaderField: "Authorization") }

  @Test func shouldSignACatalogRequestAsTheAWSGetObjectExample() throws {
    let client = try F.client(
      ScriptedTransport(), url: "https://examplebucket.s3.amazonaws.com/", credentials: FixedCredentials(try Self.s3()), clock: { Self.instant })
    let request = try client.requester.request(client.origin.resolve(try F.path("test.txt")), headers: ["Range": "bytes=0-9"], credential: try Self.s3())
    #expect(
      Self.authorization(of: request)
        == "AWS4-HMAC-SHA256 Credential=\(Self.keyID)/20130524/us-east-1/s3/aws4_request,SignedHeaders=host;range;x-amz-content-sha256;x-amz-date,"
        + "Signature=f0e8bdb87c964420e857bd35b5d6ed310bd44f0170aba48dd91039c6036bdb41")
    for (name, value) in CatalogRequester.headers { #expect(request.value(forHTTPHeaderField: name) == value) }
    #expect(!request.httpShouldHandleCookies)
  }

  @Test func shouldKeepConditionalHeadersOnASignedRequest() async throws {
    let server = CatalogServer()
    server.serve("index.json", try F.index([]), etag: "\"i1\"")
    let client = try F.client(server, credentials: FixedCredentials(try Self.s3()), clock: { Self.instant })
    #expect(try await client.fetchIndex(validator: Self.conditional) == .notModified)
    let request = try #require(server.requests.first)
    #expect(request.value(forHTTPHeaderField: "If-None-Match") == "\"i1\"")
    #expect(request.value(forHTTPHeaderField: "If-Modified-Since") == "Fri, 24 May 2013 00:00:00 GMT")
    #expect(Self.authorization(of: request) == (try Self.signature(of: request.url, at: Self.instant)))
  }

  @Test func shouldSignEachRedirectHopForItsOwnPathAndTime() async throws {
    let server = CatalogServer()
    server.serve(raw: "catalog.example.org/library/index.json", .init(status: 307, headers: ["Location": "/library/v2/a(b)/index.json"]))
    server.serve("v2/a(b)/index.json", try F.index([]))
    let ticks = Mutex(0)
    let client = try F.client(
      server, credentials: FixedCredentials(try Self.s3()),
      clock: {
        ticks.withLock { ticks in
          defer { ticks += 1 }
          return Self.instant.addingTimeInterval(TimeInterval(ticks))
        }
      })
    #expect(try await client.fetchIndex(validator: nil).value != nil)
    #expect(server.requests.map { $0.url?.path(percentEncoded: true) } == ["/library/index.json", "/library/v2/a%28b%29/index.json"])
    #expect(server.requests.map { $0.value(forHTTPHeaderField: "x-amz-date") } == ["20130524T000000Z", "20130524T000001Z"])
    for (hop, request) in server.requests.enumerated() {
      #expect(Self.authorization(of: request) == (try Self.signature(of: request.url, at: Self.instant.addingTimeInterval(TimeInterval(hop)))))
    }
  }

  @Test func shouldNeverSignForAnotherOriginOrFolder() async throws {
    for location in ["https://evil.example/library/index.json", "https://catalog.example.org:444/library/index.json", "/other/index.json", "/library/%2e%2e/other/index.json"] {
      let server = CatalogServer()
      server.serve(raw: "catalog.example.org/library/index.json", .init(status: 307, headers: ["Location": location]))
      let client = try F.client(server, credentials: FixedCredentials(try Self.s3()))
      #expect(await CatalogClientTests.error { try await client.fetchIndex(validator: nil) }?.code == "catalog.cross_origin_redirect", "\(location)")
      #expect(server.requests.count == 1)
      #expect(throws: CatalogError.self) {
        try client.requester.request(try #require(URL(string: "https://evil.example/library/index.json")), headers: [:], credential: try Self.s3())
      }
    }
  }

  @Test func shouldSignAResumedDownloadWithItsRange() async throws {
    let directory = try ReaderStoreFixture.temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let server = RangeServer()
    let client = try F.client(ScriptedTransport(status: 500), credentials: FixedCredentials(try Self.s3()), clock: { Self.instant })
    let downloader = CatalogDownloader(client: client, transport: server, directory: directory)
    let data = Data(repeating: 0x61, count: 10_000)
    let file = CatalogFile(path: try F.path("big.md"), bytes: data.count, sha256: try F.digest(of: data))
    server.serve(file.path.text, .init(data: data, failAfter: 4_096))
    #expect(await CatalogClientTests.error { try await downloader.file(file) }?.code == "catalog.transport")
    server.serve(file.path.text, .init(data: data))
    #expect(try Data(contentsOf: try await downloader.file(file)) == data)
    let resumed = try #require(server.requests.last)
    #expect(resumed.value(forHTTPHeaderField: "Range") == "bytes=4096-")
    #expect(resumed.value(forHTTPHeaderField: "If-Range") == "\"v1\"")
    #expect(Self.authorization(of: resumed) == (try Self.signature(of: resumed.url, range: "bytes=4096-", at: Self.instant)))
  }

  @Test func shouldSendNothingWhenACredentialCannotBeReadOrUsed() async throws {
    let store = InMemorySecureStore()
    try store.setString("{\"kind\":\"later\"}", forKey: F.source.uuidString.lowercased())
    for credentials: any CatalogCredentials in [KeychainCatalogCredentials(store: store), FixedCredentials(try Self.s3(region: "us east"))] {
      let server = CatalogServer()
      server.serve("index.json", try F.index([]))
      #expect(await CatalogClientTests.error { try await F.client(server, credentials: credentials).fetchIndex(validator: nil) }?.code == "catalog.credentials")
      #expect(server.requests.isEmpty)
    }
  }

  @Test func shouldKeepCredentialsPerSourceInADeviceOnlyStore() throws {
    let store = InMemorySecureStore()
    let credentials = KeychainCatalogCredentials(store: store)
    let other = ReaderStoreFixture.uuid("0190f3a0-0000-7000-8000-0000000000f2")
    for credential in [.bearer("t0k"), try Self.s3(), try Self.s3(sessionToken: Self.sessionToken, region: "auto")] {
      try credentials.save(credential, for: F.source)
      #expect(try credentials.credential(for: F.source) == credential)
      #expect(try credentials.credential(for: other) == nil)
      #expect(try store.allKeys() == [F.source.uuidString.lowercased()])
    }
    #expect(throws: CatalogError.self) { try credentials.save(.bearer("bad token"), for: other) }
    #expect(throws: CatalogError.self) { try credentials.save(try Self.s3(region: "us-east-1/s3"), for: other) }
    #expect(try credentials.credential(for: other) == nil)
    try credentials.remove(for: F.source)
    #expect(try credentials.credential(for: F.source) == nil)
    #expect(KeychainCatalogCredentials.service.hasPrefix("com.shadow.apps.reader."))
  }

  @Test func shouldReadATokenAnOlderBuildSavedAndKeepWritingItTheSameWay() throws {
    let store = InMemorySecureStore()
    let key = F.source.uuidString.lowercased()
    try store.setString("abc.DEF-123_~+/==", forKey: key)
    let credentials = KeychainCatalogCredentials(store: store)
    #expect(try credentials.credential(for: F.source) == .bearer("abc.DEF-123_~+/=="))
    try credentials.save(.bearer("t0k"), for: F.source)
    #expect(try store.string(forKey: key) == "t0k")
  }

  @Test func shouldReadS3KeysInTheirFrozenStoredForm() throws {
    let store = InMemorySecureStore()
    try store.setString(
      "{\"accessKeyID\":\"\(Self.keyID)\",\"kind\":\"s3\",\"later\":1,\"region\":\"us-east-1\",\"secretAccessKey\":\"\(Self.secret)\"}",
      forKey: F.source.uuidString.lowercased())
    #expect(try KeychainCatalogCredentials(store: store).credential(for: F.source) == Self.s3())
  }

  @Test func shouldRefuseAnUnreadableItemRatherThanReadItAsNoCredential() throws {
    let keys = "\"accessKeyID\":\"\(Self.keyID)\",\"secretAccessKey\":\"\(Self.secret)\""
    let items = [
      "", "two words", "t0k\n", "\u{FEFF}t0k", "{", "{}", "[]", "{\(keys),\"region\":\"auto\"}", "{\"kind\":\"later\",\(keys),\"region\":\"auto\"}", "{\"kind\":\"s3\",\(keys)}",
      "{\"kind\":\"s3\",\(keys),\"region\":\"US EAST\"}", "{\"kind\":\"s3\",\"accessKeyID\":\"a b\",\"secretAccessKey\":\"\(Self.secret)\",\"region\":\"auto\"}",
    ]
    for item in items.map({ Data($0.utf8) }) + [Data([0xFF, 0xFE])] {
      let store = InMemorySecureStore()
      try store.setData(item, forKey: F.source.uuidString.lowercased())
      do throws(CatalogError) {
        _ = try KeychainCatalogCredentials(store: store).credential(for: F.source)
        Issue.record("an unreadable item is an error")
      } catch {
        #expect(error.code == "catalog.credentials")
        for text in [String(describing: error), String(reflecting: error), error.errorDescription ?? ""] {
          #expect(!text.contains(Self.keyID) && !text.contains(Self.secret) && !text.contains("two words"))
        }
      }
    }
  }

  @Test func shouldNeverShowACredential() throws {
    for credential in [.bearer("s3cr3t"), try Self.s3(sessionToken: Self.sessionToken)] {
      let client = try F.client(ScriptedTransport(), credentials: FixedCredentials(credential))
      for value: Any in [credential, Optional(credential) as Any, [credential], ["a": credential], client] {
        var dumped = ""
        dump(value, to: &dumped)
        for text in [String(describing: value), String(reflecting: value), dumped] {
          for hidden in ["s3cr3t", Self.keyID, Self.secret, Self.sessionToken] { #expect(!text.contains(hidden)) }
        }
      }
    }
  }

  @Test func shouldKeepCredentialsOnThisDeviceOnlyByDefault() {
    let store = KeychainCatalogCredentials.keychainStore()
    #expect(store.service == "com.shadow.apps.reader.catalog-tokens")
    guard case .device(.afterFirstUnlockThisDeviceOnly) = store.scope else {
      Issue.record("catalog credentials stay on this device")
      return
    }
  }
}
