import Foundation
import ShadowNetworking
import ShadowSyncS3

/// Builds and sends every request to one catalog. Redirects are followed here, never by the transport, so a credential goes to the catalog's own origin
/// and a redirect to any other origin is refused before anything is sent there.
struct CatalogRequester: Sendable {
  /// `URLSession` would otherwise send the app's name and build, the CFNetwork and Darwin versions, and the device's preferred languages.
  static let headers = ["User-Agent": "novel-catalog", "Accept-Language": "en", "Accept-Encoding": "identity"]
  static let timeout: TimeInterval = 30
  private static let redirectStatuses: Set<Int> = [301, 302, 303, 307, 308]
  private static let refusalBytes = 64 << 10

  let source: UUID
  let origin: CatalogOrigin
  let credentials: (any CatalogCredentials)?
  let clock: LibraryClock
  var refusalDeadline: Duration = .seconds(5)
  var pacer = GitHubPacer.shared

  func fetch(
    _ url: URL, headers: [String: String] = [:], document: CatalogDocument, maximumBytes: Int, through transport: any HTTPStreamingTransport
  ) async throws(CatalogError) -> (Data, HTTPURLResponse) {
    let streaming = try await open(url, headers: headers) { request in try await transport.stream(request) }
    guard (200..<300).contains(streaming.response.statusCode) else { return (Data(), streaming.response) }
    return (try await Self.collect(streaming, document: document, maximumBytes: maximumBytes), streaming.response)
  }

  func open(
    _ url: URL, headers: [String: String] = [:], send: (URLRequest) async throws -> HTTPStreamingResponse
  ) async throws(CatalogError) -> HTTPStreamingResponse {
    var target = url
    for _ in 0...CatalogLimits.redirects {
      let credential = try await credential(for: url)
      let request = try request(target, headers: headers, credential: credential)
      let streaming = try await Self.mapping { try await send(request) }
      switch redirect(from: streaming.response, of: target) {
      case .none:
        try checkOrigin(of: streaming.response)
        if let refusal = try await refusal(of: streaming, to: url, credential: credential) { throw refusal }
        return streaming
      case .follow(let next):
        target = next
      case .refused(let error):
        let refusal = try await refusal(of: streaming, to: url, credential: credential)
        switch (error, refusal) {
        case (.crossOriginRedirect, .wrongRegion?): throw .wrongRegion
        case (.crossOriginRedirect, .repositoryMoved?): throw .repositoryMoved
        case (.crossOriginRedirect, _): throw error
        default: throw refusal ?? error
        }
      }
    }
    throw .tooManyRedirects
  }

  static func declaredLength(of response: HTTPURLResponse) -> Int? {
    response.lowercasedHeaderFields["content-length"].flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }
  }

  private static func collect(_ streaming: HTTPStreamingResponse, document: CatalogDocument, maximumBytes: Int) async throws(CatalogError) -> Data {
    if let length = declaredLength(of: streaming.response), length > maximumBytes { throw .tooLarge(document, limit: maximumBytes) }
    var data = Data()
    do {
      for try await chunk in streaming.body {
        guard data.count + chunk.count <= maximumBytes else { throw CatalogError.tooLarge(document, limit: maximumBytes) }
        data.append(chunk)
      }
    } catch {
      throw mapped(error)
    }
    if Task.isCancelled { throw .cancelled }
    return data
  }

  func request(_ url: URL, headers: [String: String], credential: CatalogCredential?) throws(CatalogError) -> URLRequest {
    guard origin.admits(url) else { throw .crossOriginRedirect }
    var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: Self.timeout)
    request.httpMethod = "GET"
    request.httpShouldHandleCookies = false
    for (field, value) in [Self.headers, origin.headers, headers].joined() { request.setValue(value, forHTTPHeaderField: field) }
    guard let credential else { return request }
    return try credential.authorize(request, at: clock())
  }

  static func failure(of response: HTTPURLResponse, document: CatalogDocument) -> CatalogError? {
    switch response.statusCode {
    case 200..<300: nil
    case 401, 403: .unauthorized(status: response.statusCode)
    case 404, 410: .notFound(document)
    case 408, 429, 500..<600: .unavailable(status: response.statusCode, retryAfter: NetworkError.retryAfter(in: response.lowercasedHeaderFields))
    default: .unexpectedStatus(response.statusCode)
    }
  }

  static func mapping<Value>(_ body: () async throws -> Value) async throws(CatalogError) -> Value {
    do {
      return try await body()
    } catch {
      throw Self.mapped(error)
    }
  }

  static func mapped(_ error: any Error) -> CatalogError {
    switch error {
    case let error as CatalogError: error
    case is CancellationError: .cancelled
    case let error as URLError: error.code == .cancelled ? .cancelled : .transport(error)
    case NetworkError.cancelled: .cancelled
    case NetworkError.transport(let error): error.code == .cancelled ? .cancelled : .transport(error)
    case let error as CocoaError: error.code == .fileWriteOutOfSpace ? .outOfSpace : .file(error.localizedDescription)
    case let error as POSIXError: error.code == .ENOSPC ? .outOfSpace : .file(error.localizedDescription)
    default: fileFailure(error as NSError) ?? .transport(URLError(.unknown))
    }
  }

  private static func fileFailure(_ error: NSError) -> CatalogError? {
    switch error.domain {
    case NSCocoaErrorDomain: error.code == CocoaError.fileWriteOutOfSpace.rawValue ? .outOfSpace : .file(error.localizedDescription)
    case NSPOSIXErrorDomain: error.code == Int(ENOSPC) ? .outOfSpace : .file(error.localizedDescription)
    default: nil
    }
  }

  private enum Redirect {
    case none
    case follow(URL)
    case refused(CatalogError)
  }

  private func redirect(from response: HTTPURLResponse, of url: URL) -> Redirect {
    guard Self.redirectStatuses.contains(response.statusCode) else { return .none }
    guard let location = response.lowercasedHeaderFields["location"], let next = URL(string: location, relativeTo: url)?.absoluteURL else {
      return .refused(.unexpectedStatus(response.statusCode))
    }
    let target = next.standardized
    return origin.admits(target) ? .follow(target) : .refused(.crossOriginRedirect)
  }

  private func credential(for url: URL) async throws(CatalogError) -> CatalogCredential? {
    guard origin.gitHub != nil else { return try savedCredential() }
    return .bearer(
      try await Self.mapping {
        try await pacer.admit(to: origin.base, isIndex: url == origin.index) {
          guard let token = try savedCredential()?.token else { throw CatalogError.tokenMissing }
          return token
        }
      })
  }

  private func savedCredential() throws(CatalogError) -> CatalogCredential? {
    try credentials?.credential(for: source, at: origin.address)
  }

  /// The body is the server's, so only an S3 error's `Code` is used and nothing of it is kept.
  private func refusal(of streaming: HTTPStreamingResponse, to url: URL, credential: CatalogCredential?) async throws(CatalogError) -> CatalogError? {
    if origin.gitHub != nil, let token = credential?.token {
      let isIndex = url == origin.index
      if let error = GitHubRefusal.error(of: streaming.response, isIndex: isIndex, at: clock()) {
        await pacer.hold(token: token, to: origin.base, after: error)
        return error
      }
      if isIndex, streaming.response.statusCode < 400 { await pacer.release(token: token, to: origin.base) }
      return nil
    }
    guard case .s3 = credential else { return nil }
    let response = streaming.response
    guard (response.statusCode >= 400 && response.statusCode != 416) || Self.redirectStatuses.contains(response.statusCode) else { return nil }
    let unnamed: CatalogError? = response.statusCode == 400 ? .unauthorized(status: 400) : nil
    let oversized = Self.declaredLength(of: response).map { $0 > Self.refusalBytes } ?? false
    guard !oversized, let body = await Self.readRefusal(streaming.body, deadline: refusalDeadline) else {
      if Task.isCancelled { throw .cancelled }
      return unnamed
    }
    let headers = response.lowercasedHeaderFields
    switch S3ErrorKind(status: response.statusCode, headers: headers, body: body) {
    case .invalidKey: return .keyRejected
    case .signatureMismatch: return .signatureRejected
    case .accessDenied: return .accessDenied
    case .wrongRegion: return .wrongRegion
    case .clockSkew: return .clockSkew
    case .rateLimited: return .unavailable(status: response.statusCode, retryAfter: NetworkError.retryAfter(in: headers))
    case .noSuchBucket: return .bucketNotFound
    case .other: return unnamed
    case .noSuchKey: return nil
    }
  }

  private static func readRefusal(_ body: AsyncThrowingStream<Data, any Error>, deadline: Duration) async -> Data? {
    await withTaskGroup(of: Data?.self) { group in
      group.addTask {
        var data = Data()
        do {
          for try await chunk in body {
            data.append(chunk)
            if data.count > refusalBytes { return nil }
          }
        } catch {
          return nil
        }
        return Task.isCancelled ? nil : data
      }
      group.addTask {
        try? await Task.sleep(for: deadline)
        return nil
      }
      defer { group.cancelAll() }
      return await group.next() ?? nil
    }
  }

  /// A transport that follows redirects itself reports where it ended up; one that left the origin has already gone there, so nothing it returned is used.
  private func checkOrigin(of response: HTTPURLResponse) throws(CatalogError) {
    guard let url = response.url else { return }
    guard origin.gitHub == nil ? origin.contains(url) : origin.admits(url) else { throw .crossOriginRedirect }
  }
}
