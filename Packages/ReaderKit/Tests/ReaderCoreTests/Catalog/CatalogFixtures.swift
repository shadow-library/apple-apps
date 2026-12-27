import Foundation
import ReaderCore
import ShadowCore
import ShadowNetworking
import ShadowReading
import ShadowTestSupport
import Synchronization

enum CatalogFixtures {
  static let base = "https://catalog.example.org/library/"
  static let source = ReaderStoreFixture.source

  static func sourceURL(_ text: String = base) throws -> SourceURL {
    try ReaderStoreFixture.url(text)
  }

  static func client(
    _ transport: any HTTPStreamingTransport, url: String = base, credentials: (any CatalogCredentials)? = nil, clock: @escaping LibraryClock = { Date() }
  ) throws -> CatalogClient {
    try CatalogClient(source: source, url: try sourceURL(url), transport: transport, credentials: credentials, clock: clock)
  }

  static func path(_ text: String) throws -> CatalogPath {
    guard let path = CatalogPath(text) else { throw ReaderFixtureError(description: "\(text) is not a catalog path") }
    return path
  }

  static func digest(of data: Data) throws -> ContentDigest {
    guard let digest = ContentDigest(ReadingHash.sha256Hex(data)) else { throw ReaderFixtureError(description: "a SHA-256 is not a digest") }
    return digest
  }

  static func entry(
    _ id: String, title: String, author: String? = nil, genres: [NovelGenre] = [], tags: [String] = [], description: String? = nil, language: String? = "en",
    status: ReadingStatus? = .ongoing, kind: ReadingKind = .text, chapters: Int = 3, words: Int? = nil, updatedAtMillis: Int64? = nil
  ) throws -> ShardEntry {
    ShardEntry(
      id: try ReaderStoreFixture.novel(id), revision: "r-\(id)", status: status, title: title, author: author, language: language, kind: kind,
      genres: genres, tags: tags, description: description, chapters: chapters, words: words, updatedAtMillis: updatedAtMillis, novel: try path("novels/\(id)/novel.json"))
  }

  static func json(_ value: some Encodable) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    return try encoder.encode(value)
  }

  static func shard(_ path: String, entries: [ShardEntry]) throws -> (CatalogIndex.Shard, Data) {
    let catalogPath = try self.path(path)
    let json = try json(entries)
    let data = catalogPath.isZip ? storedZip(name: "shard.json", contents: json) : json
    return (CatalogIndex.Shard(path: catalogPath, count: entries.count, bytes: data.count, sha256: try digest(of: data)), data)
  }

  static func index(_ shards: [CatalogIndex.Shard], updates: String? = "updates.json") throws -> Data {
    let index = CatalogIndex(
      name: "Public Repository", contact: "reports@example.org", updatedAtMillis: 1_796_544_000_000, count: shards.reduce(0) { $0 + $1.count }, shards: shards,
      updates: try updates.map(path))
    return try json(index)
  }

  static func chapter(_ id: String, number: Int, text: String) throws -> (NovelManifest.Chapter, Data) {
    let data = Data(text.utf8)
    let digest = try digest(of: data)
    let chapter = NovelManifest.Chapter(
      id: try ReaderStoreFixture.chapter(id), number: number, title: "Chapter \(number)", words: 3, sha256: digest, bytes: data.count,
      path: try path("novels/n/chapters/\(id).\(digest.hex.prefix(8)).md"))
    return (chapter, data)
  }

  static func storedZip(name: String, contents: Data) -> Data {
    let nameBytes = Data(name.utf8)
    let crc = CRC32.checksum(contents)
    var local = Data()
    local.append(le32: 0x0403_4b50)
    local.append(le16: 20)
    local.append(le16: 0)
    local.append(le16: 0)
    local.append(le32: 0)
    local.append(le32: crc)
    local.append(le32: UInt32(contents.count))
    local.append(le32: UInt32(contents.count))
    local.append(le16: UInt16(nameBytes.count))
    local.append(le16: 0)
    local.append(nameBytes)
    local.append(contents)
    var central = Data()
    central.append(le32: 0x0201_4b50)
    central.append(le16: 20)
    central.append(le16: 20)
    central.append(le16: 0)
    central.append(le16: 0)
    central.append(le32: 0)
    central.append(le32: crc)
    central.append(le32: UInt32(contents.count))
    central.append(le32: UInt32(contents.count))
    central.append(le16: UInt16(nameBytes.count))
    central.append(le16: 0)
    central.append(le16: 0)
    central.append(le16: 0)
    central.append(le16: 0)
    central.append(le32: 0)
    central.append(le32: 0)
    central.append(nameBytes)
    var end = Data()
    end.append(le32: 0x0605_4b50)
    end.append(le16: 0)
    end.append(le16: 0)
    end.append(le16: 1)
    end.append(le16: 1)
    end.append(le32: UInt32(central.count))
    end.append(le32: UInt32(local.count))
    end.append(le16: 0)
    return local + central + end
  }
}

extension Data {
  fileprivate mutating func append(le16 value: UInt16) {
    Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
  }

  fileprivate mutating func append(le32 value: UInt32) {
    Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
  }
}

struct FixedCredentials: CatalogCredentials {
  let credential: CatalogCredential?

  init(_ credential: CatalogCredential?) {
    self.credential = credential
  }

  init(token: String?) {
    credential = token.map(CatalogCredential.bearer)
  }

  func credential(for source: UUID, at address: SourceURL) throws(CatalogError) -> CatalogCredential? { credential }
}

/// A static catalog served from a route table as streamed bodies, answering `If-None-Match` with 304 when the route's ETag matches. Bodies are produced
/// only as they are read, in chunks, and the bytes handed out are counted, so a test can tell how much of a body a reader consumed.
final class CatalogServer: HTTPStreamingTransport {
  static let chunkSize = 4_096

  struct Route: Sendable {
    var status = 200
    var body = Data()
    var headers: [String: String] = [:]
  }

  private struct State {
    var routes: [String: Route] = [:]
    var requests: [URLRequest] = []
    var consumed = 0
  }

  private final class Shared: Sendable {
    let state = Mutex(State())

    func withLock<T>(_ body: (inout State) -> T) -> T {
      state.withLock { body(&$0) }
    }
  }

  private final class Cursor: Sendable {
    let offset = Mutex(0)
  }

  private let shared = Shared()

  func stream(_ request: URLRequest) async throws -> HTTPStreamingResponse {
    guard let url = request.url else { throw URLError(.badURL) }
    let key = url.host(percentEncoded: false).map { $0 + url.path(percentEncoded: false) } ?? url.path(percentEncoded: false)
    let route = shared.withLock { state -> Route? in
      state.requests.append(request)
      return state.routes[key]
    }
    guard let route else { return try respond(to: request, status: 404, body: Data("missing".utf8), headers: [:]) }
    if let etag = route.headers["ETag"], request.value(forHTTPHeaderField: "If-None-Match") == etag {
      return try respond(to: request, status: 304, body: Data(), headers: ["ETag": etag])
    }
    return try respond(to: request, status: route.status, body: route.body, headers: route.headers)
  }

  func serve(_ path: String, _ body: Data, etag: String? = nil, host: String = "catalog.example.org", headers: [String: String] = [:]) {
    var headers = headers
    if let etag { headers["ETag"] = etag }
    serve(raw: host + "/library/" + path, Route(body: body, headers: headers))
  }

  func serve(raw key: String, _ route: Route) {
    shared.withLock { $0.routes[key] = route }
  }

  var requests: [URLRequest] { shared.withLock { $0.requests } }
  var consumed: Int { shared.withLock { $0.consumed } }

  func requests(to path: String) -> [URLRequest] {
    requests.filter { $0.url?.path(percentEncoded: false) == "/library/" + path }
  }

  private func respond(to request: URLRequest, status: Int, body: Data, headers: [String: String]) throws -> HTTPStreamingResponse {
    guard let url = request.url, let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers) else {
      throw URLError(.badURL)
    }
    let shared = self.shared
    let cursor = Cursor()
    let stream = AsyncThrowingStream<Data, any Error>(unfolding: {
      let chunk = cursor.offset.withLock { offset -> Data? in
        guard offset < body.count else { return nil }
        let end = Swift.min(offset + Self.chunkSize, body.count)
        defer { offset = end }
        return body.subdata(in: offset..<end)
      }
      if let chunk { shared.withLock { $0.consumed += chunk.count } }
      return chunk
    })
    return HTTPStreamingResponse(response: response, body: stream)
  }
}

/// A transport that answers every request with one scripted response.
struct ScriptedTransport: HTTPStreamingTransport, DownloadTransport {
  let respond: @Sendable (URLRequest) async throws -> HTTPStreamingResponse

  init(status: Int = 200, headers: [String: String] = [:], body: Data = Data(), url: URL? = nil) {
    respond = { request in
      guard let responseURL = url ?? request.url, let response = HTTPURLResponse(url: responseURL, statusCode: status, httpVersion: nil, headerFields: headers)
      else { throw URLError(.badURL) }
      return HTTPStreamingResponse(
        response: response,
        body: AsyncThrowingStream {
          $0.yield(body)
          $0.finish()
        })
    }
  }

  init(respond: @escaping @Sendable (URLRequest) async throws -> HTTPStreamingResponse) {
    self.respond = respond
  }

  init(error: URLError) {
    respond = { _ in throw error }
  }

  func stream(_ request: URLRequest) async throws -> HTTPStreamingResponse { try await respond(request) }

  func download(_ request: URLRequest) async throws -> HTTPStreamingResponse { try await respond(request) }
}

/// Serves downloads as streamed bodies in fixed-size chunks, honouring `Range` from a byte offset, and counts how many run at once.
final class RangeServer: DownloadTransport {
  struct File: Sendable {
    var data: Data
    var etag: String? = "\"v1\""
    var lastModified: String?
    var honoursRange = true
    var failAfter: Int?
  }

  private struct State {
    var files: [String: File] = [:]
    var requests: [URLRequest] = []
    var running = 0
    var peak = 0
  }

  private let state = Mutex(State())
  let chunkSize: Int
  let delay: Duration?

  init(chunkSize: Int = 1_024, delay: Duration? = nil) {
    self.chunkSize = chunkSize
    self.delay = delay
  }

  func serve(_ path: String, _ file: File) {
    state.withLock { $0.files["/library/" + path] = file }
  }

  var requests: [URLRequest] { state.withLock { $0.requests } }
  var peakConcurrency: Int { state.withLock { $0.peak } }

  func download(_ request: URLRequest) async throws -> HTTPStreamingResponse {
    guard let url = request.url else { throw URLError(.badURL) }
    let file = state.withLock { state -> File? in
      state.requests.append(request)
      state.running += 1
      state.peak = max(state.peak, state.running)
      return state.files[url.path(percentEncoded: false)]
    }
    guard let file else {
      finish()
      return try StubHTTPStreamingTransport.response(to: request, status: 404, steps: [])
    }
    var status = 200
    var body = file.data
    var headers = ["Content-Length": "\(file.data.count)"]
    if let etag = file.etag { headers["ETag"] = etag }
    if let lastModified = file.lastModified { headers["Last-Modified"] = lastModified }
    if file.honoursRange, let range = request.value(forHTTPHeaderField: "Range"), range.hasPrefix("bytes="), let start = Int(range.dropFirst(6).dropLast()) {
      let ifRange = request.value(forHTTPHeaderField: "If-Range")
      if ifRange == nil || ifRange == file.etag || ifRange == file.lastModified {
        status = 206
        body = file.data.subdata(in: start..<file.data.count)
        headers["Content-Range"] = "bytes \(start)-\(file.data.count - 1)/\(file.data.count)"
      }
    }
    var steps = [StubHTTPStreamingTransport.Step]()
    var offset = 0
    while offset < body.count {
      if let failAfter = file.failAfter, offset >= failAfter {
        steps.append(.failure(URLError(.networkConnectionLost)))
        break
      }
      let end = Swift.min(offset + chunkSize, body.count)
      steps.append(.chunk(body.subdata(in: offset..<end)))
      if let delay { steps.append(.delay(delay)) }
      offset = end
    }
    let response = try StubHTTPStreamingTransport.response(to: request, status: status, headers: headers, steps: steps)
    return HTTPStreamingResponse(response: response.response, body: finishing(response.body))
  }

  private func finishing(_ body: AsyncThrowingStream<Data, any Error>) -> AsyncThrowingStream<Data, any Error> {
    let (stream, continuation) = AsyncThrowingStream<Data, any Error>.makeStream()
    let forwarder = Task {
      defer { finish() }
      do {
        for try await chunk in body { continuation.yield(chunk) }
        continuation.finish()
      } catch {
        continuation.finish(throwing: error)
      }
    }
    continuation.onTermination = { _ in forwarder.cancel() }
    return stream
  }

  private func finish() {
    state.withLock { $0.running -= 1 }
  }
}
