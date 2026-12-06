import Foundation
import ShadowNetworking

public struct CatalogValidator: Codable, Hashable, Sendable {
  public let etag: String?
  public let lastModified: String?

  public init?(etag: String?, lastModified: String?) {
    let etag = etag.flatMap(Self.headerValue)
    let lastModified = lastModified.flatMap(Self.headerValue)
    guard etag != nil || lastModified != nil else { return nil }
    self.etag = etag
    self.lastModified = lastModified
  }

  private enum CodingKeys: String, CodingKey {
    case etag, lastModified
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let etag = try container.decodeIfPresent(String.self, forKey: .etag)
    let lastModified = try container.decodeIfPresent(String.self, forKey: .lastModified)
    guard let validator = CatalogValidator(etag: etag, lastModified: lastModified), validator.etag == etag, validator.lastModified == lastModified else {
      throw ContractViolation(reason: "a stored validator is not a header value")
    }
    self = validator
  }

  init?(response: HTTPURLResponse) {
    let headers = response.lowercasedHeaderFields
    self.init(etag: headers["etag"], lastModified: headers["last-modified"])
  }

  /// `If-Range` takes only a strong entity tag.
  var strongETag: String? {
    guard let etag, !etag.hasPrefix("W/") else { return nil }
    return etag
  }

  var conditionalHeaders: [String: String] {
    var headers = [String: String]()
    if let etag { headers["If-None-Match"] = etag }
    if let lastModified { headers["If-Modified-Since"] = lastModified }
    return headers
  }

  private static func headerValue(_ text: String) -> String? {
    let trimmed = text.trimmingCharacters(in: .whitespaces)
    guard !trimmed.isEmpty, trimmed.utf8.count <= CatalogLimits.validatorBytes, trimmed.utf8.allSatisfy({ (0x20...0x7E).contains($0) }) else { return nil }
    return trimmed
  }
}

public enum CatalogFetch<Value: Sendable>: Sendable {
  case notModified
  case fetched(Value, validator: CatalogValidator?)

  public var value: Value? {
    guard case .fetched(let value, _) = self else { return nil }
    return value
  }
}

extension CatalogFetch: Equatable where Value: Equatable {}

public struct CatalogFile: Hashable, Sendable {
  public let path: CatalogPath
  public let bytes: Int?
  public let sha256: ContentDigest
  public let maximumBytes: Int

  public init(path: CatalogPath, bytes: Int?, sha256: ContentDigest, maximumBytes: Int = CatalogLimits.chapterBytes) {
    self.path = path
    self.bytes = bytes
    self.sha256 = sha256
    self.maximumBytes = bytes ?? maximumBytes
  }

  var document: CatalogDocument { .file(path.text) }
}

extension NovelManifest.Bundle {
  public var file: CatalogFile { CatalogFile(path: path, bytes: bytes, sha256: sha256, maximumBytes: CatalogLimits.bundleBytes) }
}
