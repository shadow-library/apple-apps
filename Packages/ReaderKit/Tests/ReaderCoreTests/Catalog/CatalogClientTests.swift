import Foundation
import ShadowKeychain
import ShadowNetworking
import ShadowTestSupport
import Testing

@testable import ReaderCore

@Suite("CatalogClient", TestTimeLimit.quick)
struct CatalogClientTests {
  private typealias F = CatalogFixtures

  @Test func shouldSendGenericHeadersWithoutCookiesOrAToken() async throws {
    let server = CatalogServer()
    server.serve("index.json", try F.index([]))
    _ = try await F.client(server).fetchIndex(validator: nil)
    let request = try #require(server.requests.first)
    #expect(request.url?.absoluteString == "https://catalog.example.org/library/index.json")
    #expect(request.allHTTPHeaderFields == ["User-Agent": "novel-catalog", "Accept-Language": "en", "Accept-Encoding": "identity"])
    #expect(!request.httpShouldHandleCookies)
    #expect(request.timeoutInterval > 0)
    let configuration = CatalogClient.sessionConfiguration()
    #expect(configuration.httpCookieAcceptPolicy == .never)
    #expect(!configuration.httpShouldSetCookies)
    #expect(configuration.urlCache == nil)
  }

  @Test func shouldAnswerNotModifiedWhenTheIndexETagStillMatches() async throws {
    let server = CatalogServer()
    server.serve("index.json", try F.index([]), etag: "\"i1\"")
    let client = try F.client(server)
    guard case .fetched(_, let validator) = try await client.fetchIndex(validator: nil) else {
      Issue.record("the first fetch reads the index")
      return
    }
    #expect(validator?.etag == "\"i1\"")
    #expect(try await client.fetchIndex(validator: validator) == .notModified)
    #expect(server.requests.last?.value(forHTTPHeaderField: "If-None-Match") == "\"i1\"")
    server.serve("index.json", try F.index([]), etag: "\"i2\"")
    guard case .fetched(_, let next) = try await client.fetchIndex(validator: validator) else {
      Issue.record("a changed index is read again")
      return
    }
    #expect(next?.etag == "\"i2\"")
  }

  @Test func shouldRefuseANotModifiedAnswerToAnUnconditionalRequest() async throws {
    #expect(await Self.error { try await F.client(ScriptedTransport(status: 304)).fetchIndex(validator: nil) }?.code == "catalog.unexpected_status")
  }

  @Test func shouldSendTheBearerTokenOnlyWhenOneIsConfigured() async throws {
    let server = CatalogServer()
    server.serve("index.json", try F.index([]))
    _ = try await F.client(server, credentials: FixedCredentials(token: "s3cr3t")).fetchIndex(validator: nil)
    _ = try await F.client(server, credentials: FixedCredentials(token: nil)).fetchIndex(validator: nil)
    #expect(server.requests.map { $0.value(forHTTPHeaderField: "Authorization") } == ["Bearer s3cr3t", nil])
  }

  @Test func shouldRefuseATokenThatCouldInjectAHeader() async throws {
    let server = CatalogServer()
    server.serve("index.json", try F.index([]))
    let error = await Self.error { try await F.client(server, credentials: FixedCredentials(token: "a\r\nX-Evil: 1")).fetchIndex(validator: nil) }
    #expect(error?.code == "catalog.invalid_token")
    #expect(server.requests.isEmpty)
  }

  @Test func shouldFollowASameOriginRedirectWithTheToken() async throws {
    let server = CatalogServer()
    server.serve(raw: "catalog.example.org/library/index.json", .init(status: 301, headers: ["Location": "/library/v2/index.json"]))
    server.serve("v2/index.json", try F.index([]))
    let fetch = try await F.client(server, credentials: FixedCredentials(token: "t0k")).fetchIndex(validator: nil)
    #expect(fetch.value != nil)
    #expect(server.requests.map { $0.url?.path(percentEncoded: false) } == ["/library/index.json", "/library/v2/index.json"])
    #expect(server.requests.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == "Bearer t0k" })
  }

  @Test func shouldRefuseARedirectToAnotherOriginWithoutContactingIt() async throws {
    for location in ["https://evil.example/library/index.json", "http://catalog.example.org/library/index.json", "https://catalog.example.org:444/x"] {
      let server = CatalogServer()
      server.serve(raw: "catalog.example.org/library/index.json", .init(status: 302, headers: ["Location": location]))
      server.serve("index.json", try F.index([]), host: "evil.example")
      let error = await Self.error { try await F.client(server, credentials: FixedCredentials(token: "t0k")).fetchIndex(validator: nil) }
      #expect(error?.code == "catalog.cross_origin_redirect", "\(location)")
      #expect(server.requests.count == 1)
      #expect(server.requests.allSatisfy { $0.url?.host() == "catalog.example.org" })
    }
  }

  @Test func shouldRefuseAResponseATransportFetchedFromAnotherOrigin() async throws {
    let transport = ScriptedTransport(body: try F.index([]), url: URL(string: "https://evil.example/index.json"))
    #expect(await Self.error { try await F.client(transport).fetchIndex(validator: nil) }?.code == "catalog.cross_origin_redirect")
  }

  @Test func shouldStopAfterTooManyRedirects() async throws {
    let server = CatalogServer()
    server.serve(raw: "catalog.example.org/library/index.json", .init(status: 307, headers: ["Location": "/library/index.json"]))
    #expect(await Self.error { try await F.client(server).fetchIndex(validator: nil) }?.code == "catalog.too_many_redirects")
    #expect(server.requests.count == CatalogLimits.redirects + 1)
  }

  @Test func shouldNameEachStatusFailure() async throws {
    let cases: [(Int, String)] = [
      (401, "catalog.unauthorized"), (403, "catalog.unauthorized"), (404, "catalog.not_found"), (410, "catalog.not_found"), (429, "catalog.unavailable"),
      (503, "catalog.unavailable"), (418, "catalog.unexpected_status"),
    ]
    for (status, code) in cases {
      let transport = ScriptedTransport(status: status, headers: ["Retry-After": "30"])
      let error = await Self.error { try await F.client(transport).fetchIndex(validator: nil) }
      #expect(error?.code == code, "\(status)")
      if status == 503, case .unavailable(_, let retryAfter) = error { #expect(retryAfter == .seconds(30)) }
    }
  }

  @Test func shouldMapTransportFailuresAndCancellation() async throws {
    #expect(await Self.error { try await F.client(ScriptedTransport(error: URLError(.notConnectedToInternet))).fetchIndex(validator: nil) }?.code == "catalog.transport")
    #expect(await Self.error { try await F.client(ScriptedTransport(error: URLError(.cancelled))).fetchIndex(validator: nil) }?.code == "catalog.cancelled")
  }

  @Test func shouldVerifyAShardAgainstTheIndexHash() async throws {
    let server = CatalogServer()
    let (shard, data) = try F.shard("shards/0000.json", entries: [try F.entry("n-1", title: "One")])
    server.serve("shards/0000.json", data)
    let client = try F.client(server)
    #expect(try await client.fetchShard(shard).entries.map(\.id.text) == ["n-1"])
    var tampered = data
    tampered[tampered.startIndex + 2] ^= 0x01
    server.serve("shards/0000.json", tampered)
    #expect(await Self.error { try await client.fetchShard(shard) }?.code == "catalog.hash_mismatch")
  }

  @Test func shouldFetchAManifestConditionallyAndCheckItsIdentity() async throws {
    let server = CatalogServer()
    let manifest = try ReaderStoreFixture.fixture("catalog-contract/novel-v1.json")
    server.serve("novels/3f1c/novel.json", manifest, etag: "W/\"m1\"")
    let client = try F.client(server)
    let novel = try ReaderStoreFixture.novel()
    let path = try F.path("novels/3f1c/novel.json")
    guard case .fetched(let fetched, let validator) = try await client.fetchNovelManifest(novel, at: path, validator: nil) else {
      Issue.record("the first fetch reads the manifest")
      return
    }
    #expect(fetched.id == novel)
    #expect(try await client.fetchNovelManifest(novel, at: path, validator: validator) == .notModified)
    let other = try ReaderStoreFixture.novel("other")
    #expect(await Self.error { try await client.fetchNovelManifest(other, at: path, validator: nil) }?.code == "catalog.identity_mismatch")
  }

  @Test func shouldKeepAChapterOnlyWhenItsSizeAndHashMatch() async throws {
    let directory = try ReaderStoreFixture.temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let server = CatalogServer()
    let (chapter, data) = try F.chapter("c-1", number: 1, text: "# One\n\nThe lamp flickered.")
    server.serve(chapter.path.text, data)
    let client = try F.client(server)
    let url = try await client.fetchChapter(chapter, into: directory)
    #expect(try Data(contentsOf: url) == data)
    #expect(url.lastPathComponent == chapter.sha256.hex)
    try FileManager.default.removeItem(at: url)

    server.serve(chapter.path.text, Data("# One\n\nThe lamp flickered!".utf8))
    #expect(await Self.error { try await client.fetchChapter(chapter, into: directory) }?.code == "catalog.hash_mismatch")
    server.serve(chapter.path.text, data + Data("x".utf8))
    #expect(await Self.error { try await client.fetchChapter(chapter, into: directory) }?.code == "catalog.too_large")
    server.serve(chapter.path.text, data.dropLast())
    #expect(await Self.error { try await client.fetchChapter(chapter, into: directory) }?.code == "catalog.size_mismatch")
    #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false)).isEmpty)
  }

  @Test func shouldKeepTokensPerSourceInADeviceOnlyStore() throws {
    let store = InMemorySecureStore()
    let credentials = KeychainCatalogCredentials(store: store)
    let other = ReaderStoreFixture.uuid("0190f3a0-0000-7000-8000-0000000000f2")
    try credentials.save("t0k", for: F.source)
    #expect(try credentials.token(for: F.source) == "t0k")
    #expect(try credentials.token(for: other) == nil)
    #expect(try store.allKeys() == [F.source.uuidString.lowercased()])
    #expect(throws: CatalogError.self) { try credentials.save("bad token", for: other) }
    try credentials.remove(for: F.source)
    #expect(try credentials.token(for: F.source) == nil)
    #expect(KeychainCatalogCredentials.service.hasPrefix("com.shadow.apps.reader."))
  }

  @Test func shouldStopReadingABodyAsSoonAsItPassesItsLimit() async throws {
    let server = CatalogServer()
    let client = try F.client(server)
    let oversized = Data(repeating: 0x20, count: CatalogLimits.manifestBytes + 3 * CatalogServer.chunkSize)

    server.serve("index.json", oversized)
    #expect(await Self.error { try await client.fetchIndex(validator: nil) }?.code == "catalog.too_large")
    #expect(server.consumed <= CatalogLimits.indexBytes + CatalogServer.chunkSize)

    let (shard, _) = try F.shard("shards/0000.json", entries: [try F.entry("n-1", title: "One")])
    let before = server.consumed
    server.serve("shards/0000.json", oversized)
    #expect(await Self.error { try await client.fetchShard(shard) }?.code == "catalog.too_large")
    #expect(server.consumed - before <= shard.bytes + CatalogServer.chunkSize)

    let novel = try ReaderStoreFixture.novel()
    let manifestStart = server.consumed
    server.serve("novels/3f1c/novel.json", oversized)
    #expect(await Self.error { try await client.fetchNovelManifest(novel, at: try F.path("novels/3f1c/novel.json"), validator: nil) }?.code == "catalog.too_large")
    #expect(server.consumed - manifestStart < oversized.count)

    let directory = try ReaderStoreFixture.temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let (chapter, _) = try F.chapter("c-1", number: 1, text: "short")
    let chapterStart = server.consumed
    server.serve(chapter.path.text, oversized)
    #expect(await Self.error { try await client.fetchChapter(chapter, into: directory) }?.code == "catalog.too_large")
    #expect(server.consumed - chapterStart <= CatalogServer.chunkSize)

    let errorStart = server.consumed
    server.serve(raw: "catalog.example.org/library/updates.json", .init(status: 500, body: oversized))
    #expect(await Self.error { try await client.fetchUpdates(try F.path("updates.json"), validator: nil) }?.code == "catalog.unavailable")
    #expect(server.consumed == errorStart)
  }

  @Test func shouldRefuseADeclaredLengthOverTheLimitBeforeReadingAnything() async throws {
    let server = CatalogServer()
    let body = Data(repeating: 0x20, count: CatalogLimits.indexBytes + 1)
    server.serve("index.json", body, headers: ["Content-Length": "\(body.count)"])
    #expect(await Self.error { try await F.client(server).fetchIndex(validator: nil) }?.code == "catalog.too_large")
    #expect(server.consumed == 0)
  }

  @Test func shouldLeaveBundlesToTheDownloader() async throws {
    let directory = try ReaderStoreFixture.temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let server = CatalogServer()
    let bundle = NovelManifest.Bundle(path: try F.path("n.shadownovel"), bytes: CatalogLimits.imageBytes + 1, sha256: try ReaderStoreFixture.hash("a"))
    #expect(await Self.error { try await F.client(server).fetchFile(bundle.file, into: directory) }?.code == "catalog.too_large")
    #expect(server.requests.isEmpty)
  }

  @Test func shouldRefuseRedirectsWithCredentialsOrOutsideTheCatalog() async throws {
    let locations = [
      "https://user:pw@catalog.example.org/library/v2/index.json", "/other/index.json", "/library/../other/index.json", "/library/%2e%2e/other/index.json",
      "/library/%2E./other/index.json", "/library/..%2f..%2fother/index.json", "/library/a%2f..%2f..%2fx", "/library/a%5c..%5cx", "/library-evil/x",
    ]
    for location in locations {
      let server = CatalogServer()
      server.serve(raw: "catalog.example.org/library/index.json", .init(status: 302, headers: ["Location": location]))
      server.serve(raw: "catalog.example.org/other/index.json", .init(body: try F.index([])))
      #expect(await Self.error { try await F.client(server).fetchIndex(validator: nil) }?.code == "catalog.cross_origin_redirect", "\(location)")
      #expect(server.requests.count == 1)
    }
  }

  @Test func shouldTellLoopbackHostsFromLookalikes() throws {
    for text in ["http://localhost.evil.example/c", "http://127.0.0.1.evil.example/c", "http://0x7f000001/c", "http://2130706433/c", "http://evil.example/c"] {
      #expect(CatalogContractTests.code { try CatalogOrigin(try F.sourceURL(text)) } == "catalog.insecure_source", "\(text)")
    }
    #expect(throws: Never.self) { _ = try CatalogOrigin(try F.sourceURL("http://[::1]:8080/catalog")) }
  }

  @Test func shouldKeepTokensOnThisDeviceOnlyByDefault() {
    let store = KeychainCatalogCredentials.keychainStore()
    #expect(store.service == "com.shadow.apps.reader.catalog-tokens")
    guard case .device(.afterFirstUnlockThisDeviceOnly) = store.scope else {
      Issue.record("catalog tokens stay on this device")
      return
    }
  }

  @Test func shouldNameFileFailuresAndRunningOutOfSpace() {
    #expect(CatalogRequester.mapped(CocoaError(.fileWriteOutOfSpace)).code == "catalog.out_of_space")
    #expect(CatalogRequester.mapped(POSIXError(.ENOSPC)).code == "catalog.out_of_space")
    #expect(CatalogRequester.mapped(NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC))).code == "catalog.out_of_space")
    #expect(CatalogRequester.mapped(CocoaError(.fileWriteNoPermission)).code == "catalog.file")
    #expect(CatalogRequester.mapped(POSIXError(.EACCES)).code == "catalog.file")
    #expect(CatalogRequester.mapped(URLError(.timedOut)).code == "catalog.transport")
  }

  static func error<Value>(_ body: () async throws -> Value) async -> CatalogError? {
    do {
      _ = try await body()
      return nil
    } catch let error as CatalogError {
      return error
    } catch {
      return nil
    }
  }
}
