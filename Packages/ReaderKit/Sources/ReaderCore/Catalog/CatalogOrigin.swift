import Foundation

/// The directory a catalog is served from. Every request goes to a ``CatalogPath`` under it, on its own scheme, host and port.
public struct CatalogOrigin: Hashable, Sendable {
  static let indexPath = "index.json"
  private static let loopbackHosts: Set<String> = ["localhost", "127.0.0.1", "::1", "[::1]"]

  public let base: URL
  let scheme: String
  let host: String
  let port: Int

  public init(_ source: SourceURL) throws(CatalogError) {
    guard let url = source.url, let scheme = url.scheme?.lowercased(), let host = url.host(percentEncoded: false)?.lowercased(), !host.isEmpty else {
      throw .invalidSource("the address has no scheme or host")
    }
    guard scheme == "https" || (scheme == "http" && Self.loopbackHosts.contains(host)) else { throw .insecureSource(host) }
    var text = url.absoluteString
    if text.hasSuffix("/" + Self.indexPath) { text.removeLast(Self.indexPath.count) }
    if !text.hasSuffix("/") { text += "/" }
    guard let base = URL(string: text) else { throw .invalidSource("the address cannot be rebuilt") }
    self.base = base
    self.scheme = scheme
    self.host = host
    port = url.port ?? Self.defaultPort(scheme)
  }

  public var index: URL { base.appending(path: Self.indexPath, directoryHint: .notDirectory) }

  public func resolve(_ path: CatalogPath) -> URL {
    base.appending(path: path.text, directoryHint: .notDirectory)
  }

  public func contains(_ url: URL) -> Bool {
    guard let scheme = url.scheme?.lowercased(), let host = url.host(percentEncoded: false)?.lowercased() else { return false }
    return scheme == self.scheme && host == self.host && (url.port ?? Self.defaultPort(scheme)) == port
  }

  /// Same origin, no user information, and under the catalog's own directory. An encoded dot, slash or backslash is refused outright: standardizing
  /// leaves `%2e%2e` in place, so a server decoding it would climb out of the directory the prefix check saw.
  public func admits(_ url: URL) -> Bool {
    guard contains(url), url.user() == nil, url.password() == nil else { return false }
    let path = url.standardized.path(percentEncoded: true)
    let folded = path.lowercased()
    guard !["%2e", "%2f", "%5c"].contains(where: folded.contains) else { return false }
    return path.hasPrefix(base.path(percentEncoded: true))
  }

  private static func defaultPort(_ scheme: String) -> Int {
    scheme == "https" ? 443 : 80
  }
}
