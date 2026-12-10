import Foundation

/// Signs a request built elsewhere. Its address is rewritten to the encoding that is signed, so the bytes sent are the bytes signed.
public struct S3RequestSigner: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
  private static let ownedHeaders: Set<String> = ["x-amz-date", "x-amz-content-sha256", "x-amz-security-token"]

  private let signer: S3Signer

  public init(credentials: S3Credentials, region: String) throws(S3ConfigurationError) {
    guard S3Configuration.isValidRegion(region) else { throw .invalidRegion }
    signer = S3Signer(credentials: credentials, region: region)
  }

  /// An address S3 cannot sign (one that is not UTF-8 once decoded) comes back without an `Authorization` header, for the server to refuse.
  public func sign(_ request: URLRequest, at date: Date) -> URLRequest {
    var signed = request
    for name in Self.ownedHeaders.union(["authorization", "host"]) { signed.setValue(nil, forHTTPHeaderField: name) }
    guard let url = request.url, var components = URLComponents(url: url, resolvingAgainstBaseURL: true), let host = components.encodedHost?.lowercased(), !host.isEmpty,
      let path = S3URIEncoding.decode(components.percentEncodedPath, plusAsSpace: false), let query = Self.query(components.percentEncodedQuery)
    else { return signed }
    components.encodedHost = host
    if components.port == Self.defaultPort(components.scheme) { components.port = nil }

    let signable = S3SignableRequest(
      method: request.httpMethod ?? "GET", host: components.port.map { "\(host):\($0)" } ?? host, path: path, query: query, headers: Self.signedHeaders(of: signed),
      payloadHash: S3Signer.hexSHA256(request.httpBody ?? Data()))
    components.percentEncodedPath = signable.canonicalURI
    components.percentEncodedQuery = query.isEmpty ? nil : signable.canonicalQuery
    guard let target = components.url else { return signed }
    signed.url = target
    for (name, value) in signer.authorizedHeaders(for: signable, at: date) { signed.setValue(value, forHTTPHeaderField: name) }
    return signed
  }

  public var description: String { "S3RequestSigner(redacted)" }

  public var debugDescription: String { description }

  public var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }

  /// Front ends rewrite some headers before the signature is checked (Google's appends to `Accept-Encoding`), so beyond `x-amz-*` only `Range` is signed.
  private static func signedHeaders(of request: URLRequest) -> [String: String] {
    var headers = [String: String]()
    for (name, value) in request.allHTTPHeaderFields ?? [:] {
      let name = name.lowercased()
      if name == "range" || name.hasPrefix("x-amz-") { headers[name] = value }
    }
    return headers
  }

  private static func query(_ encoded: String?) -> [(name: String, value: String)]? {
    var items = [(name: String, value: String)]()
    for item in (encoded ?? "").split(separator: "&") {
      let parts = item.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map { S3URIEncoding.decode(String($0), plusAsSpace: false) }
      guard let name = parts[0], let value = parts.count == 2 ? parts[1] : "" else { return nil }
      items.append((name, value))
    }
    return items
  }

  private static func defaultPort(_ scheme: String?) -> Int {
    scheme?.lowercased() == "http" ? 80 : 443
  }
}
