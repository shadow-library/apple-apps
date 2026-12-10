import Foundation
import ShadowSyncS3

/// Where a catalog lives in an S3-compatible bucket: the address its source record keeps, and the region its requests are signed for, which no record keeps.
public struct S3CatalogLocation: Hashable, Sendable {
  public enum Jurisdiction: String, CaseIterable, Sendable {
    case automatic
    case eu
    case us
    case fedramp
  }

  public enum Provider: Hashable, Sendable {
    case amazon(region: String)
    case cloudflare(account: String, jurisdiction: Jurisdiction)
    case google
    case other(endpoint: URL, region: String, addressing: S3Configuration.AddressingStyle)
  }

  private static let accountLength = 32

  public let url: SourceURL
  public let region: String

  public init(provider: Provider, bucket: String, folder: String = "") throws(S3ConfigurationError) {
    let configuration = try S3Configuration(
      endpoint: try Self.endpoint(of: provider), region: Self.region(of: provider), bucket: bucket,
      keyPrefix: folder.trimmingCharacters(in: CharacterSet(charactersIn: "/")), addressingStyle: Self.addressing(of: provider, bucket: bucket),
      allowsInsecureLocalhost: true)
    url = try Self.address(of: configuration)
    region = configuration.region
  }

  private static func endpoint(of provider: Provider) throws(S3ConfigurationError) -> URL {
    switch provider {
    case .amazon(let region):
      guard S3Configuration.isValidRegion(region) else { throw .invalidRegion }
      return try endpoint(host: "s3.\(region).amazonaws.com")
    case .cloudflare(let account, let jurisdiction):
      let account = account.lowercased()
      guard LowerHex.matches(account, lengths: accountLength...accountLength) else { throw .invalidEndpoint("An account id is \(accountLength) hexadecimal digits.") }
      return try endpoint(host: account + (jurisdiction == .automatic ? "" : ".\(jurisdiction.rawValue)") + ".r2.cloudflarestorage.com")
    case .google: return try endpoint(host: "storage.googleapis.com")
    case .other(let endpoint, _, _): return endpoint
    }
  }

  private static func endpoint(host: String) throws(S3ConfigurationError) -> URL {
    guard let url = URL(string: "https://\(host)") else { throw .invalidEndpoint("It is not an absolute URL.") }
    return url
  }

  private static func region(of provider: Provider) -> String {
    switch provider {
    case .amazon(let region), .other(_, let region, _): region
    case .cloudflare, .google: "auto"
    }
  }

  private static func addressing(of provider: Provider, bucket: String) -> S3Configuration.AddressingStyle {
    switch provider {
    case .amazon: bucket.contains(".") ? .path : .virtualHosted
    case .cloudflare, .google: .path
    case .other(_, _, let addressing): addressing
    }
  }

  private static func address(of configuration: S3Configuration) throws(S3ConfigurationError) -> SourceURL {
    guard var components = URLComponents(url: configuration.endpoint, resolvingAgainstBaseURL: false), let host = components.encodedHost else {
      throw .invalidEndpoint("It has no host.")
    }
    var folders = configuration.keyPrefix.isEmpty ? [] : [configuration.keyPrefix]
    switch configuration.addressingStyle {
    case .path: folders.insert(configuration.bucket, at: 0)
    case .virtualHosted: components.encodedHost = "\(configuration.bucket).\(host)"
    }
    if components.port == (components.scheme == "http" ? 80 : 443) { components.port = nil }
    components.percentEncodedPath = "/" + folders.map { $0 + "/" }.joined()
    guard let url = components.string.flatMap(SourceURL.init) else { throw .invalidEndpoint("It cannot be rebuilt.") }
    return url
  }
}
