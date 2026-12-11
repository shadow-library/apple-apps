import CryptoKit
import Foundation
import ShadowNetworking

public enum CatalogDownloadEvent: Sendable {
  case progress(ContentDigest, received: Int, total: Int?)
  case completed(ContentDigest, URL)
  case failed(ContentDigest, CatalogError)
}

/// Downloads catalog files by content: a file is kept as `files/<sha256>` only after its size and SHA-256 are the ones the catalog lists, and a transfer
/// cut short stays in `partial/` to resume with `Range` (and `If-Range` when the server gave a validator). A resumed file that fails its hash is
/// fetched once more from its start before the failure is reported.
public actor CatalogDownloader {
  public static let concurrency = 4
  static let progressStep = 64 << 10

  private let requester: CatalogRequester
  private let transport: any DownloadTransport
  private let partials: URL
  private let files: URL
  private var busy = Set<ContentDigest>()

  public init(client: CatalogClient, transport: any DownloadTransport = CatalogDownloader.defaultTransport(), directory: URL) {
    requester = client.requester
    self.transport = transport
    partials = directory.appending(path: "partial", directoryHint: .isDirectory)
    files = directory.appending(path: "files", directoryHint: .isDirectory)
  }

  public static func sessionConfiguration() -> URLSessionConfiguration {
    let configuration = CatalogClient.sessionConfiguration()
    configuration.timeoutIntervalForResource = 6 * 60 * 60
    return configuration
  }

  public static func defaultTransport() -> URLSessionTransport {
    URLSessionTransport(configuration: sessionConfiguration(), redirects: .refuse)
  }

  /// Every distinct file once, at most ``concurrency`` at a time; the stream ends when all have completed or failed, and ending it early cancels them.
  public nonisolated func download(_ requested: [CatalogFile]) -> AsyncStream<CatalogDownloadEvent> {
    var seen = Set<ContentDigest>()
    let distinct = requested.filter { seen.insert($0.sha256).inserted }
    let (events, continuation) = AsyncStream<CatalogDownloadEvent>.makeStream()
    let work = Task {
      await withTaskGroup(of: Void.self) { group in
        var pending = distinct[...]
        var running = 0
        while true {
          if running < Self.concurrency, !Task.isCancelled, let file = pending.popFirst() {
            running += 1
            group.addTask {
              do {
                let url = try await self.file(file) { received, total in continuation.yield(.progress(file.sha256, received: received, total: total)) }
                continuation.yield(.completed(file.sha256, url))
              } catch {
                continuation.yield(.failed(file.sha256, CatalogRequester.mapped(error)))
              }
            }
            continue
          }
          guard running > 0, await group.next() != nil else { break }
          running -= 1
        }
      }
      continuation.finish()
    }
    continuation.onTermination = { _ in work.cancel() }
    return events
  }

  public func file(_ file: CatalogFile, progress: @escaping @Sendable (Int, Int?) -> Void = { _, _ in }) async throws(CatalogError) -> URL {
    let claimed = busy.insert(file.sha256).inserted
    defer { if claimed { busy.remove(file.sha256) } }
    let name = claimed ? file.sha256.hex : "\(file.sha256.hex).\(UUID().uuidString.lowercased())"
    let transfer = Transfer(
      file: file, requester: requester, transport: transport, partial: partials.appending(path: name + ".part", directoryHint: .notDirectory),
      destination: files.appending(path: file.sha256.hex, directoryHint: .notDirectory), progress: progress)
    return try await transfer.run(keepsPartial: claimed)
  }
}

private struct Transfer: Sendable {
  private enum Restart: Error {
    case fromStart(status: Int)
  }

  let file: CatalogFile
  let requester: CatalogRequester
  let transport: any DownloadTransport
  let partial: URL
  let destination: URL
  let progress: @Sendable (Int, Int?) -> Void

  private var validatorFile: URL { partial.appendingPathExtension("validator") }

  @concurrent
  func run(keepsPartial: Bool) async throws(CatalogError) -> URL {
    if FileManager.default.fileExists(atPath: destination.path(percentEncoded: false)) {
      if isIntact(destination) { return destination }
      remove(destination)
    }
    if let bytes = file.bytes, bytes > requester.origin.maximumFileBytes { throw .tooLarge(file.document, limit: requester.origin.maximumFileBytes) }
    try prepareDirectories()
    defer { if !keepsPartial { discardPartial() } }
    var retried = false
    while true {
      let resumes = size(of: partial) > 0
      do {
        return try await attempt()
      } catch Restart.fromStart(let status) {
        discardPartial()
        guard !retried else { throw .unexpectedStatus(status) }
        retried = true
      } catch CatalogError.hashMismatch(let document) {
        guard resumes, !retried else { throw .hashMismatch(document) }
        retried = true
      } catch {
        throw CatalogRequester.mapped(error)
      }
    }
  }

  private func attempt() async throws -> URL {
    var offset = size(of: partial)
    if let bytes = file.bytes, offset > bytes {
      discardPartial()
      offset = 0
    }
    if let bytes = file.bytes, offset == bytes, offset > 0 { return try verifyAndKeep(hasher: try hasher(over: partial), received: offset) }

    var headers = [String: String]()
    if offset > 0 {
      headers["Range"] = "bytes=\(offset)-"
      if let validator = storedValidator(), let ifRange = validator.strongETag ?? validator.lastModified { headers["If-Range"] = ifRange }
    }
    let streaming = try await requester.open(requester.origin.resolve(file.path), headers: headers) { request in try await transport.download(request) }
    switch streaming.response.statusCode {
    case 206 where offset > 0:
      guard Self.rangeStart(of: streaming.response, total: file.bytes) == offset else { throw Restart.fromStart(status: 206) }
    case 200:
      if let length = CatalogRequester.declaredLength(of: streaming.response), length > file.maximumBytes {
        throw CatalogError.sizeMismatch(file.document, expected: file.bytes ?? file.maximumBytes, received: length)
      }
      offset = 0
      try Data().write(to: partial)
      storeValidator(CatalogValidator(response: streaming.response))
    case 206, 416:
      throw Restart.fromStart(status: streaming.response.statusCode)
    default:
      throw CatalogRequester.failure(of: streaming.response, document: file.document) ?? .unexpectedStatus(streaming.response.statusCode)
    }

    var hasher = offset > 0 ? try hasher(over: partial) : SHA256()
    var received = offset
    var reported = offset
    let handle = try FileHandle(forWritingTo: partial)
    defer { try? handle.close() }
    try handle.truncate(atOffset: UInt64(offset))
    for try await chunk in streaming.body {
      try Task.checkCancellation()
      guard received + chunk.count <= file.maximumBytes else {
        discardPartial()
        throw CatalogError.sizeMismatch(file.document, expected: file.bytes ?? file.maximumBytes, received: received + chunk.count)
      }
      try handle.write(contentsOf: chunk)
      hasher.update(data: chunk)
      received += chunk.count
      if received - reported >= CatalogDownloader.progressStep {
        reported = received
        progress(received, file.bytes)
      }
    }
    try Task.checkCancellation()
    try handle.close()
    if let bytes = file.bytes, received < bytes { throw CatalogError.transport(URLError(.networkConnectionLost)) }
    progress(received, file.bytes)
    return try verifyAndKeep(hasher: hasher, received: received)
  }

  private func verifyAndKeep(hasher: SHA256, received: Int) throws -> URL {
    if let bytes = file.bytes, received != bytes {
      discardPartial()
      throw CatalogError.sizeMismatch(file.document, expected: bytes, received: received)
    }
    guard Self.hex(hasher.finalize()) == file.sha256.hex else {
      discardPartial()
      throw CatalogError.hashMismatch(file.document)
    }
    do {
      if FileManager.default.fileExists(atPath: destination.path(percentEncoded: false)) {
        _ = try FileManager.default.replaceItemAt(destination, withItemAt: partial)
      } else {
        try FileManager.default.moveItem(at: partial, to: destination)
      }
    } catch {
      throw CatalogRequester.mapped(error)
    }
    remove(validatorFile)
    return destination
  }

  /// `Content-Range: bytes <start>-<end>/<total>`; the start, provided the total is unknown (`*`) or the one the catalog lists.
  static func rangeStart(of response: HTTPURLResponse, total expected: Int?) -> Int? {
    guard let value = response.lowercasedHeaderFields["content-range"], value.hasPrefix("bytes ") else { return nil }
    let spec = value.dropFirst("bytes ".count)
    let parts = spec.split(separator: "/", maxSplits: 1)
    guard parts.count == 2, let dash = parts[0].firstIndex(of: "-"), let start = Int(parts[0][..<dash]) else { return nil }
    if parts[1] != "*", let expected, Int(parts[1]) != expected { return nil }
    return start
  }

  private func prepareDirectories() throws(CatalogError) {
    do {
      try FileManager.default.createDirectory(at: partial.deletingLastPathComponent(), withIntermediateDirectories: true)
      try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
    } catch {
      throw CatalogRequester.mapped(error)
    }
  }

  private func hasher(over url: URL) throws -> SHA256 {
    var hasher = SHA256()
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
    return hasher
  }

  private func isIntact(_ url: URL) -> Bool {
    if let bytes = file.bytes, size(of: url) != bytes { return false }
    guard let hasher = try? hasher(over: url) else { return false }
    return Self.hex(hasher.finalize()) == file.sha256.hex
  }

  private func size(of url: URL) -> Int {
    let attributes = try? FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))
    return (attributes?[.size] as? NSNumber)?.intValue ?? 0
  }

  private func storedValidator() -> CatalogValidator? {
    guard let data = try? Data(contentsOf: validatorFile) else { return nil }
    return try? JSONDecoder().decode(CatalogValidator.self, from: data)
  }

  private func storeValidator(_ validator: CatalogValidator?) {
    guard let validator, let data = try? JSONEncoder().encode(validator) else { return remove(validatorFile) }
    try? data.write(to: validatorFile, options: .atomic)
  }

  private func discardPartial() {
    remove(partial)
    remove(validatorFile)
  }

  private func remove(_ url: URL) {
    try? FileManager.default.removeItem(at: url)
  }

  private static func hex(_ digest: SHA256.Digest) -> String {
    digest.map { String(format: "%02x", $0) }.joined()
  }
}
