import Foundation
import ReaderCore

/// The catalog's `contact` is untrusted text: only an email address or an `https:` page passes, rebuilt from its parts. Anything else is shown as plain
/// text and never opened.
nonisolated enum CatalogReportLink: Equatable, Sendable {
  case email(address: String, url: URL)
  case web(host: String, url: URL)

  static let localCharacters = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.!#$%&'*+/=?^_`{|}~-")

  var url: URL {
    switch self {
    case .email(_, let url), .web(_, let url): url
    }
  }

  static func make(contact: String, novel: NovelID, title: String, catalog: SourceURL) -> CatalogReportLink? {
    let trimmed = contact.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, !trimmed.contains(where: { $0.isWhitespace || $0.isNewline }) else { return nil }
    let lowered = trimmed.lowercased()
    if lowered.hasPrefix("mailto:") { return email(String(trimmed.dropFirst("mailto:".count)), novel: novel, title: title, catalog: catalog) }
    if lowered.hasPrefix("https://") { return web(trimmed) }
    guard !lowered.contains(":") else { return nil }
    return email(trimmed, novel: novel, title: title, catalog: catalog)
  }

  private static func email(_ text: String, novel: NovelID, title: String, catalog: SourceURL) -> CatalogReportLink? {
    let address = String(text.prefix { $0 != "?" })
    let parts = address.split(separator: "@", omittingEmptySubsequences: false)
    guard parts.count == 2, let local = parts.first, let domain = parts.last, !local.isEmpty, local.count <= 64, local.allSatisfy(localCharacters.contains) else {
      return nil
    }
    guard let host = URLComponents(string: "https://\(domain)")?.encodedHost, host.contains("."), !host.hasPrefix("."), !host.hasSuffix(".") else { return nil }
    var components = URLComponents()
    components.scheme = "mailto"
    components.path = "\(local)@\(host)"
    components.queryItems = [
      URLQueryItem(name: "subject", value: String(localized: "Report: \(title)", table: "Browse")),
      URLQueryItem(name: "body", value: String(localized: "Novel: \(title) (\(novel.text))\nCatalog: \(catalog.text)\n\n", table: "Browse")),
    ]
    guard let url = components.url else { return nil }
    return .email(address: "\(local)@\(host)", url: url)
  }

  private static func web(_ text: String) -> CatalogReportLink? {
    guard let given = URLComponents(string: text), given.scheme?.lowercased() == "https", given.user == nil, given.password == nil,
      let host = given.encodedHost, !host.isEmpty
    else { return nil }
    var components = URLComponents()
    components.scheme = "https"
    components.encodedHost = host.lowercased()
    components.port = given.port == 443 ? nil : given.port
    components.percentEncodedPath = given.percentEncodedPath.isEmpty ? "/" : given.percentEncodedPath
    components.percentEncodedQuery = given.percentEncodedQuery
    guard let url = components.url else { return nil }
    return .web(host: host.lowercased(), url: url)
  }
}
