import Foundation
import ShadowNetworking

/// Where catalog downloads come from. The foreground implementation is `URLSessionTransport`; an app that downloads in the background implements it over
/// its background `URLSession`, handing the delivered file over as the body. Redirects must come back as responses, never be followed.
public protocol DownloadTransport: Sendable {
  func download(_ request: URLRequest) async throws -> HTTPStreamingResponse
}

extension URLSessionTransport: DownloadTransport {
  public func download(_ request: URLRequest) async throws -> HTTPStreamingResponse {
    try await stream(request)
  }
}
