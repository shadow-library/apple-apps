import Foundation
import ReaderCore
import SwiftUI

nonisolated enum CatalogAddressProblem: String, Error, Equatable, Sendable {
  case empty
  case malformed
  case unsupportedScheme
  case noHost
  case insecure
  case credentials
  case gitHub
  case query
  case fragment
}

/// Stored in one canonical form (lowercase scheme, punycode host, no default port or `index.json`, a trailing slash) so one catalog cannot be added twice.
nonisolated enum CatalogAddress {
  static let loopbackHosts: Set<String> = ["localhost", "127.0.0.1", "::1"]

  static func parse(_ text: String) -> Result<SourceURL, CatalogAddressProblem> {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return .failure(.empty) }
    guard !trimmed.contains(where: \.isWhitespace) else { return .failure(.malformed) }
    let written = trimmed.contains("://") ? trimmed : "https://" + trimmed
    guard var components = URLComponents(string: written), let scheme = components.scheme?.lowercased() else { return .failure(.malformed) }
    guard scheme == "https" || scheme == "http" else { return .failure(.unsupportedScheme) }
    guard let host = components.host?.lowercased(), !host.isEmpty else { return .failure(.noHost) }
    guard components.user == nil, components.password == nil else { return .failure(.credentials) }
    guard GitHubAddress(trimmed) == nil else { return .failure(.gitHub) }
    guard components.query == nil else { return .failure(.query) }
    guard components.fragment == nil else { return .failure(.fragment) }
    let bareHost = host.hasPrefix("[") && host.hasSuffix("]") ? String(host.dropFirst().dropLast()) : host
    guard scheme == "https" || loopbackHosts.contains(bareHost) else { return .failure(.insecure) }
    components.scheme = scheme
    if components.host != host { components.host = host }
    if components.port == (scheme == "https" ? 443 : 80) { components.port = nil }
    var path = components.path
    if path.hasSuffix("/index.json") || path == "index.json" { path.removeLast("index.json".count) }
    if !path.hasSuffix("/") { path += "/" }
    components.path = path
    guard let canonical = components.string, let source = SourceURL(canonical), (try? CatalogOrigin(source)) != nil else { return .failure(.malformed) }
    return .success(source)
  }

  /// The ASCII (punycode) host, so a look-alike name such as `pаypal.com` with a Cyrillic а reads as `xn--pypal-4ve.com`.
  static func host(of url: SourceURL) -> String {
    URLComponents(string: url.text)?.encodedHost ?? url.text
  }

  static func display(_ url: SourceURL) -> String {
    URLComponents(string: url.text)?.string ?? url.text
  }

  static func short(_ url: SourceURL) -> String {
    let address = display(url)
    let bare = address.hasPrefix("https://") ? String(address.dropFirst("https://".count)) : address
    return bare.hasSuffix("/") ? String(bare.dropLast()) : bare
  }

  /// SwiftUI hyphenates a long word where it wraps, and that hyphen would read as part of the address. A break allowed after every character needs none.
  static func breakable(_ text: String) -> String { text.map(String.init).joined(separator: "\u{200B}") }

  static func message(_ problem: CatalogAddressProblem) -> String {
    switch problem {
    case .empty: String(localized: "Enter the catalog’s address.", table: "Settings")
    case .malformed: String(localized: "This isn’t a web address.", table: "Settings")
    case .unsupportedScheme: String(localized: "A catalog’s address starts with https://.", table: "Settings")
    case .noHost: String(localized: "The address needs a server name, like catalog.example.com.", table: "Settings")
    case .insecure: String(localized: "A catalog must use https://. Plain http:// works only for a catalog on this computer.", table: "Settings")
    case .credentials: String(localized: "Leave the user name and password out of the address. Put an access token in its own field.", table: "Settings")
    case .gitHub: String(localized: "This is a GitHub repository. Choose GitHub above and paste the address under Repository.", table: "Settings")
    case .query: String(localized: "Leave out the part after “?”. A catalog’s address is only its location.", table: "Settings")
    case .fragment: String(localized: "Leave out the part after “#”. A catalog’s address is only its location.", table: "Settings")
    }
  }
}

nonisolated enum CatalogTokenInput: Equatable, Sendable {
  case none
  case valid(String)
  case invalid

  init(_ text: String) {
    var token = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if token.lowercased().hasPrefix("bearer ") { token = String(token.dropFirst("bearer ".count)).trimmingCharacters(in: .whitespaces) }
    if token.isEmpty {
      self = .none
    } else {
      self = CatalogToken.isValid(token) ? .valid(token) : .invalid
    }
  }

  var token: String? {
    guard case .valid(let token) = self else { return nil }
    return token
  }
}

extension CatalogTokenInput: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
  var description: String {
    switch self {
    case .none: "CatalogTokenInput.none"
    case .valid: "CatalogTokenInput.valid(redacted)"
    case .invalid: "CatalogTokenInput.invalid"
    }
  }

  var debugDescription: String { description }

  var customMirror: Mirror { Mirror(self, children: ["state": description]) }
}

extension Text {
  init(address: String) {
    self = Text(verbatim: CatalogAddress.breakable(address)).accessibilityLabel(Text(verbatim: address))
  }
}
