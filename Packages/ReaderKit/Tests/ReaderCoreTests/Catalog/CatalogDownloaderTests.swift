import Foundation
import ShadowNetworking
import ShadowTestSupport
import Testing

@testable import ReaderCore

@Suite("CatalogDownloader", TestTimeLimit.standard)
struct CatalogDownloaderTests {
  private typealias F = CatalogFixtures

  private struct Setup {
    let directory: URL
    let server: RangeServer
    let downloader: CatalogDownloader

    func partial(_ file: CatalogFile) -> URL {
      directory.appending(path: "partial/\(file.sha256.hex).part")
    }

    func kept(_ file: CatalogFile) -> URL {
      directory.appending(path: "files/\(file.sha256.hex)")
    }
  }

  private static func setup(chunkSize: Int = 1_024, delay: Duration? = nil, credentials: (any CatalogCredentials)? = nil) throws -> Setup {
    let directory = try ReaderStoreFixture.temporaryDirectory()
    let server = RangeServer(chunkSize: chunkSize, delay: delay)
    let client = try F.client(ScriptedTransport(status: 500), credentials: credentials)
    return Setup(directory: directory, server: server, downloader: CatalogDownloader(client: client, transport: server, directory: directory))
  }

  private static func payload(_ seed: UInt8, count: Int = 10_000) -> Data {
    Data((0..<count).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ Int(seed)) })
  }

  private static func file(_ path: String, _ data: Data) throws -> CatalogFile {
    CatalogFile(path: try F.path(path), bytes: data.count, sha256: try F.digest(of: data))
  }

  private static func exists(_ url: URL) -> Bool {
    FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
  }

  @Test func shouldKeepAVerifiedFileByItsHashAndAskForIdentityEncoding() async throws {
    let setup = try Self.setup(credentials: FixedCredentials(token: "t0k"))
    defer { try? FileManager.default.removeItem(at: setup.directory) }
    let data = Self.payload(1)
    let file = try Self.file("novels/n/chapters/c-1.md", data)
    setup.server.serve(file.path.text, .init(data: data))
    let url = try await setup.downloader.file(file)
    #expect(url == setup.kept(file))
    #expect(try Data(contentsOf: url) == data)
    #expect(!Self.exists(setup.partial(file)))
    let request = try #require(setup.server.requests.first)
    #expect(request.value(forHTTPHeaderField: "Accept-Encoding") == "identity")
    #expect(request.value(forHTTPHeaderField: "Range") == nil)
    #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer t0k")
    #expect(try await setup.downloader.file(file) == url)
    #expect(setup.server.requests.count == 1)
  }

  @Test func shouldResumeAnInterruptedDownloadWithRangeAndIfRange() async throws {
    let setup = try Self.setup()
    defer { try? FileManager.default.removeItem(at: setup.directory) }
    let data = Self.payload(2)
    let file = try Self.file("big.md", data)
    setup.server.serve(file.path.text, .init(data: data, failAfter: 4_096))
    let first = await Self.error { _ = try await setup.downloader.file(file) }
    #expect(first?.code == "catalog.transport")
    let partialSize = try Data(contentsOf: setup.partial(file)).count
    #expect(partialSize == 4_096)

    setup.server.serve(file.path.text, .init(data: data))
    let url = try await setup.downloader.file(file)
    #expect(try Data(contentsOf: url) == data)
    let resumed = try #require(setup.server.requests.last)
    #expect(resumed.value(forHTTPHeaderField: "Range") == "bytes=4096-")
    #expect(resumed.value(forHTTPHeaderField: "If-Range") == "\"v1\"")
  }

  @Test func shouldAskIfRangeWithTheLastModifiedDateWhenTheETagIsWeakAndWithNothingWhenThereIsNoDate() async throws {
    let date = "Fri, 24 May 2013 00:00:00 GMT"
    for (lastModified, expected) in [(date, date), (nil, nil)] as [(String?, String?)] {
      let setup = try Self.setup()
      defer { try? FileManager.default.removeItem(at: setup.directory) }
      let data = Self.payload(4)
      let file = try Self.file("big.md", data)
      setup.server.serve(file.path.text, .init(data: data, etag: "W/\"v1\"", lastModified: lastModified, failAfter: 4_096))
      #expect(await Self.error { _ = try await setup.downloader.file(file) }?.code == "catalog.transport")
      setup.server.serve(file.path.text, .init(data: data, etag: "W/\"v1\"", lastModified: lastModified))
      #expect(try Data(contentsOf: try await setup.downloader.file(file)) == data)
      let resumed = try #require(setup.server.requests.last)
      #expect(resumed.value(forHTTPHeaderField: "Range") == "bytes=4096-")
      #expect(resumed.value(forHTTPHeaderField: "If-Range") == expected)
    }
  }

  @Test func shouldStartOverWhenTheServerAnswersARangeWithTheWholeFile() async throws {
    let setup = try Self.setup()
    defer { try? FileManager.default.removeItem(at: setup.directory) }
    let data = Self.payload(3)
    let file = try Self.file("big.md", data)
    setup.server.serve(file.path.text, .init(data: data, failAfter: 2_048))
    _ = await Self.error { _ = try await setup.downloader.file(file) }
    setup.server.serve(file.path.text, .init(data: data, etag: "\"v2\""))
    let url = try await setup.downloader.file(file)
    #expect(try Data(contentsOf: url) == data)
    #expect(setup.server.requests.last?.value(forHTTPHeaderField: "If-Range") == "\"v1\"")
  }

  @Test func shouldRefuseAndDiscardAFileWhoseHashDiffers() async throws {
    let setup = try Self.setup()
    defer { try? FileManager.default.removeItem(at: setup.directory) }
    let data = Self.payload(4)
    let file = try Self.file("c.md", data)
    var tampered = data
    tampered[100] ^= 0xFF
    setup.server.serve(file.path.text, .init(data: tampered))
    #expect(await Self.error { _ = try await setup.downloader.file(file) }?.code == "catalog.hash_mismatch")
    #expect(!Self.exists(setup.kept(file)))
    #expect(!Self.exists(setup.partial(file)))
  }

  @Test func shouldRefuseABodyLongerThanTheCatalogLists() async throws {
    let setup = try Self.setup()
    defer { try? FileManager.default.removeItem(at: setup.directory) }
    let data = Self.payload(5)
    let file = try Self.file("c.md", data)
    setup.server.serve(file.path.text, .init(data: data + Data("tail".utf8)))
    #expect(await Self.error { _ = try await setup.downloader.file(file) }?.code == "catalog.size_mismatch")
    #expect(!Self.exists(setup.kept(file)))
  }

  @Test func shouldRefetchFromTheStartWhenAResumedFileFailsItsHash() async throws {
    let setup = try Self.setup()
    defer { try? FileManager.default.removeItem(at: setup.directory) }
    let data = Self.payload(6)
    let file = try Self.file("c.md", data)
    try FileManager.default.createDirectory(at: setup.partial(file).deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(repeating: 0xAB, count: 3_000).write(to: setup.partial(file))
    setup.server.serve(file.path.text, .init(data: data))
    let url = try await setup.downloader.file(file)
    #expect(try Data(contentsOf: url) == data)
    #expect(setup.server.requests.map { $0.value(forHTTPHeaderField: "Range") } == ["bytes=3000-", nil])
  }

  @Test func shouldDownloadABatchAtMostFourAtATimeAndEachFileOnce() async throws {
    let setup = try Self.setup(chunkSize: 512, delay: .milliseconds(2))
    defer { try? FileManager.default.removeItem(at: setup.directory) }
    var files = [CatalogFile]()
    for seed in 0..<10 {
      let data = Self.payload(UInt8(seed + 10), count: 4_000)
      let file = try Self.file("c-\(seed).md", data)
      setup.server.serve(file.path.text, .init(data: data))
      files.append(file)
    }
    var completed = Set<ContentDigest>()
    var progressed = false
    for await event in setup.downloader.download(files + [files[0]]) {
      switch event {
      case .completed(let digest, let url):
        #expect(url.lastPathComponent == digest.hex)
        completed.insert(digest)
      case .progress: progressed = true
      case .failed(_, let error): Issue.record("\(error)")
      }
    }
    #expect(completed == Set(files.map(\.sha256)))
    #expect(progressed)
    #expect(setup.server.requests.count == files.count)
    #expect(setup.server.peakConcurrency <= CatalogDownloader.concurrency)
    #expect(setup.server.peakConcurrency > 1)
  }

  @Test func shouldKeepThePartialFileWhenCancelled() async throws {
    let setup = try Self.setup(chunkSize: 256, delay: .milliseconds(20))
    defer { try? FileManager.default.removeItem(at: setup.directory) }
    let data = Self.payload(7)
    let file = try Self.file("slow.md", data)
    setup.server.serve(file.path.text, .init(data: data))
    let downloader = setup.downloader
    let task = Task { try await downloader.file(file) }
    while (try? Data(contentsOf: setup.partial(file)).count) ?? 0 < 512 { try await Task.sleep(for: .milliseconds(5)) }
    task.cancel()
    let outcome = await task.result
    guard case .failure(let error) = outcome else {
      Issue.record("a cancelled download does not complete")
      return
    }
    #expect((error as? CatalogError)?.code == "catalog.cancelled")
    let kept = try Data(contentsOf: setup.partial(file)).count
    #expect(kept > 0 && kept < data.count)
    #expect(!Self.exists(setup.kept(file)))
  }

  @Test func shouldNameAFileFailureWhenTheDownloadCannotBeKept() async throws {
    let setup = try Self.setup()
    defer { try? FileManager.default.removeItem(at: setup.directory) }
    try Data("not a directory".utf8).write(to: setup.directory.appending(path: "files"))
    let data = Self.payload(9)
    let file = try Self.file("c.md", data)
    setup.server.serve(file.path.text, .init(data: data))
    #expect(await Self.error { _ = try await setup.downloader.file(file) }?.code == "catalog.file")
  }

  @Test func shouldGiveTheDownloaderAnHoursLongResourceTimeout() {
    #expect(CatalogDownloader.sessionConfiguration().timeoutIntervalForResource >= 60 * 60)
    #expect(CatalogDownloader.sessionConfiguration().httpCookieAcceptPolicy == .never)
  }

  @Test func shouldRefuseADownloadRedirectedToAnotherOrigin() async throws {
    let directory = try ReaderStoreFixture.temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let transport = RedirectingTransport()
    let client = try F.client(ScriptedTransport(status: 500), credentials: FixedCredentials(token: "t0k"))
    let downloader = CatalogDownloader(client: client, transport: transport, directory: directory)
    let file = try Self.file("c.md", Self.payload(8))
    #expect(await Self.error { _ = try await downloader.file(file) }?.code == "catalog.cross_origin_redirect")
    #expect(transport.streaming.requests.count == 1)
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

private final class RedirectingTransport: DownloadTransport {
  let streaming = StubHTTPStreamingTransport { request in
    try StubHTTPStreamingTransport.response(to: request, status: 302, headers: ["Location": "https://cdn.evil.example/c.md"], steps: [])
  }

  func download(_ request: URLRequest) async throws -> HTTPStreamingResponse {
    try await streaming.stream(request)
  }
}
