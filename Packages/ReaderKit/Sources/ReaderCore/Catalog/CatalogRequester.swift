import Foundation
import ShadowNetworking

/// Builds and sends every request to one catalog. Redirects are followed here, never by the transport, so the token goes to the catalog's own origin
/// and a redirect to any other origin is refused before anything is sent there.
struct CatalogRequester: Sendable {
  /// `URLSession` would otherwise send the app's name and build, the CFNetwork and Darwin versions, and the device's preferred languages.
  static let headers = ["User-Agent": "novel-catalog", "Accept-Language": "en", "Accept-Encoding": "identity"]
  static let timeout: TimeInterval = 30
  private static let redirectStatuses: Set<Int> = [301, 302, 303, 307, 308]

  let source: UUID
  let origin: CatalogOrigin
  let credentials: (any CatalogCredentials)?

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
      let request = try request(target, headers: headers)
      let streaming = try await Self.mapping { try await send(request) }
      if let next = try redirect(from: streaming.response, of: target) {
        target = next
        continue
      }
      try checkOrigin(of: streaming.response)
      return streaming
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

  func request(_ url: URL, headers: [String: String]) throws(CatalogError) -> URLRequest {
    guard origin.admits(url) else { throw .crossOriginRedirect }
    var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: Self.timeout)
    request.httpMethod = "GET"
    request.httpShouldHandleCookies = false
    for (field, value) in Self.headers.merging(headers, uniquingKeysWith: { $1 }) { request.setValue(value, forHTTPHeaderField: field) }
    if let token = try credentials?.token(for: source) {
      guard CatalogToken.isValid(token) else { throw .invalidToken }
      request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    }
    return request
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

  private func redirect(from response: HTTPURLResponse, of url: URL) throws(CatalogError) -> URL? {
    guard Self.redirectStatuses.contains(response.statusCode) else { return nil }
    guard let location = response.lowercasedHeaderFields["location"], let next = URL(string: location, relativeTo: url)?.absoluteURL else {
      throw .unexpectedStatus(response.statusCode)
    }
    let target = next.standardized
    guard origin.admits(target) else { throw .crossOriginRedirect }
    return target
  }

  /// A transport that follows redirects itself reports where it ended up; one that left the origin has already gone there, so nothing it returned is used.
  private func checkOrigin(of response: HTTPURLResponse) throws(CatalogError) {
    guard let url = response.url else { return }
    guard origin.contains(url) else { throw .crossOriginRedirect }
  }
}
