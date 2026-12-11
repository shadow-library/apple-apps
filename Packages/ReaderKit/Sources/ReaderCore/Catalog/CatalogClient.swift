import Foundation
import ShadowNetworking
import ShadowReading

/// Reads one catalog's static files. It keeps no state: validators come in and go out, and the mirror keeps them.
public struct CatalogClient: Sendable {
  public let source: UUID
  public let origin: CatalogOrigin
  let requester: CatalogRequester
  private let transport: any HTTPStreamingTransport

  public init(
    source: UUID, url: SourceURL, transport: any HTTPStreamingTransport = CatalogClient.defaultTransport(), credentials: (any CatalogCredentials)? = nil,
    clock: @escaping LibraryClock = { Date() }
  ) throws(CatalogError) {
    self.init(requester: CatalogRequester(source: source, origin: try CatalogOrigin(url), credentials: credentials, clock: clock), transport: transport)
  }

  init(requester: CatalogRequester, transport: any HTTPStreamingTransport) {
    source = requester.source
    origin = requester.origin
    self.requester = requester
    self.transport = transport
  }

  public static func sessionConfiguration() -> URLSessionConfiguration {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.httpCookieAcceptPolicy = .never
    configuration.httpShouldSetCookies = false
    configuration.httpCookieStorage = nil
    configuration.urlCache = nil
    configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
    configuration.timeoutIntervalForRequest = CatalogRequester.timeout
    configuration.timeoutIntervalForResource = 10 * 60
    return configuration
  }

  public static func defaultTransport() -> URLSessionTransport {
    URLSessionTransport(configuration: sessionConfiguration(), redirects: .refuse)
  }

  public func fetchIndex(validator: CatalogValidator?) async throws(CatalogError) -> CatalogFetch<CatalogIndex> {
    try await conditional(origin.index, validator: validator, document: .index, maximumBytes: CatalogLimits.indexBytes) { data throws(CatalogError) in
      try CatalogIndex.decode(data)
    }
  }

  /// Whether the catalog still answers, and with this index. The contents are compared, since a host may ignore the validator and send the same index again.
  func stillServes(_ index: CatalogIndex?, validator: CatalogValidator?) async throws(CatalogError) -> Bool {
    switch try await fetchIndex(validator: index == nil ? nil : validator) {
    case .notModified: true
    case .fetched(let current, _): current == index
    }
  }

  public func fetchUpdates(_ path: CatalogPath, validator: CatalogValidator?) async throws(CatalogError) -> CatalogFetch<UpdatesFeed> {
    try await conditional(origin.resolve(path), validator: validator, document: .updates, maximumBytes: CatalogLimits.updatesBytes) { data throws(CatalogError) in
      try UpdatesFeed.decode(data)
    }
  }

  public func fetchShard(_ shard: CatalogIndex.Shard) async throws(CatalogError) -> CatalogShard {
    let document = CatalogDocument.shard(shard.path.text)
    let (data, response) = try await requester.fetch(origin.resolve(shard.path), document: document, maximumBytes: shard.bytes, through: transport)
    if let failure = CatalogRequester.failure(of: response, document: document) { throw failure }
    return try CatalogShard.decode(data, as: shard)
  }

  public func fetchNovelManifest(_ novel: NovelID, at path: CatalogPath, validator: CatalogValidator?) async throws(CatalogError) -> CatalogFetch<NovelManifest> {
    try await conditional(origin.resolve(path), validator: validator, document: .novel(novel.text), maximumBytes: CatalogLimits.manifestBytes) {
      data throws(CatalogError) in try NovelManifest.decode(data, expecting: novel)
    }
  }

  public func fetchNovelManifest(of entry: ShardEntry, validator: CatalogValidator?) async throws(CatalogError) -> CatalogFetch<NovelManifest> {
    try await fetchNovelManifest(entry.id, at: entry.novel, validator: validator)
  }

  public func fetchChapter(_ chapter: NovelManifest.Chapter, into directory: URL) async throws(CatalogError) -> URL {
    try await fetchFile(chapter.file, into: directory)
  }

  /// The file is written, as `<sha256>` in `directory`, only once its size and SHA-256 are the ones the catalog lists. It is read into memory, so only a
  /// chapter or an image comes this way; a bundle goes through ``CatalogDownloader``.
  public func fetchFile(_ file: CatalogFile, into directory: URL) async throws(CatalogError) -> URL {
    guard file.maximumBytes <= CatalogLimits.imageBytes else { throw .tooLarge(file.document, limit: CatalogLimits.imageBytes) }
    let (data, response) = try await requester.fetch(origin.resolve(file.path), document: file.document, maximumBytes: file.maximumBytes, through: transport)
    if let failure = CatalogRequester.failure(of: response, document: file.document) { throw failure }
    if let bytes = file.bytes, data.count != bytes { throw .sizeMismatch(file.document, expected: bytes, received: data.count) }
    guard ReadingHash.sha256Hex(data) == file.sha256.hex else { throw .hashMismatch(file.document) }
    let destination = directory.appending(path: file.sha256.hex, directoryHint: .notDirectory)
    do {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      try data.write(to: destination, options: .atomic)
    } catch {
      throw CatalogRequester.mapped(error)
    }
    return destination
  }

  private func conditional<Value: Sendable>(
    _ url: URL, validator: CatalogValidator?, document: CatalogDocument, maximumBytes: Int, decode: (Data) throws(CatalogError) -> Value
  ) async throws(CatalogError) -> CatalogFetch<Value> {
    let (data, response) = try await requester.fetch(
      url, headers: validator?.conditionalHeaders ?? [:], document: document, maximumBytes: maximumBytes, through: transport)
    if response.statusCode == 304 {
      guard validator != nil else { throw .unexpectedStatus(304) }
      return .notModified
    }
    if let failure = CatalogRequester.failure(of: response, document: document) { throw failure }
    return .fetched(try decode(data), validator: CatalogValidator(response: response))
  }
}
