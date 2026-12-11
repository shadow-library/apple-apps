import Foundation

/// The directory a catalog is served from. Every request goes to a ``CatalogPath`` under it, on its own scheme, host and port. A GitHub catalog's address is
/// a page on github.com, so its directory is the contents API of that repository, read at the branch the address names.
public struct CatalogOrigin: Hashable, Sendable {
  static let indexPath = "index.json"
  private static let loopbackHosts: Set<String> = ["localhost", "127.0.0.1", "::1", "[::1]"]

  /// The source's own address, which its credential is bound to; on GitHub not the one requests go to.
  public let address: SourceURL
  public let base: URL
  let scheme: String
  let host: String
  let port: Int
  let gitHub: GitHubCatalogLocation?

  public init(_ source: SourceURL) throws(CatalogError) {
    address = source
    if let location = GitHubCatalogLocation(serving: source) {
      base = location.contents
      scheme = "https"
      host = GitHubCatalogLocation.host
      port = 443
      gitHub = location
      return
    }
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
    gitHub = nil
  }

  public var index: URL { file(at: Self.indexPath) }

  var headers: [String: String] { gitHub == nil ? [:] : GitHubCatalogLocation.headers }

  /// Whether the host answers 404 for a file the credential may no longer read, so that a 404 alone does not say the file is gone.
  var hidesLostAccess: Bool { gitHub != nil }

  var maximumFileBytes: Int { gitHub == nil ? .max : GitHubCatalogLocation.fileBytes }

  public func resolve(_ path: CatalogPath) -> URL { file(at: path.text) }

  public func contains(_ url: URL) -> Bool {
    guard let scheme = url.scheme?.lowercased(), let host = url.host(percentEncoded: false)?.lowercased() else { return false }
    return scheme == self.scheme && host == self.host && (url.port ?? Self.defaultPort(scheme)) == port
  }

  /// Same origin, no user information, under the catalog's own directory and, on GitHub, at the same branch. An encoded dot, slash or backslash is refused
  /// outright: standardizing leaves `%2e%2e` in place, so a server decoding it would climb out of the directory the prefix check saw.
  public func admits(_ url: URL) -> Bool {
    guard contains(url), url.user() == nil, url.password() == nil else { return false }
    if let gitHub, url.query(percentEncoded: true) != gitHub.query { return false }
    let path = url.standardized.path(percentEncoded: true)
    let folded = path.lowercased()
    guard !["%2e", "%2f", "%5c"].contains(where: folded.contains) else { return false }
    return path.hasPrefix(base.path(percentEncoded: true))
  }

  private func file(at path: String) -> URL {
    let url = base.appending(path: path, directoryHint: .notDirectory)
    guard let gitHub, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
    components.percentEncodedQuery = gitHub.query
    return components.url ?? url
  }

  private static func defaultPort(_ scheme: String) -> Int {
    scheme == "https" ? 443 : 80
  }
}
