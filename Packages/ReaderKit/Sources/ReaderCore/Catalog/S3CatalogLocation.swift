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

  /// A service whose address alone says which region its requests are signed for.
  public enum Service: Hashable, Sendable {
    case amazon(region: String)
    case cloudflare
    case google

    public init?(serving source: SourceURL) {
      guard let url = source.url, url.scheme?.lowercased() == "https", (url.port ?? 443) == 443, let host = url.host(percentEncoded: false)?.lowercased() else { return nil }
      if host == S3CatalogLocation.googleHost || host.hasSuffix("." + S3CatalogLocation.googleHost) {
        self = .google
      } else if host.hasSuffix(S3CatalogLocation.cloudflareSuffix) {
        self = .cloudflare
      } else {
        guard host.hasSuffix(S3CatalogLocation.amazonSuffix) else { return nil }
        let labels = host.dropLast(S3CatalogLocation.amazonSuffix.count).split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, labels[labels.count - 2] == "s3", let region = labels.last.map(String.init), S3Configuration.isValidRegion(region) else { return nil }
        self = .amazon(region: region)
      }
    }

    public var region: String {
      switch self {
      case .amazon(let region): region
      case .cloudflare, .google: S3CatalogLocation.automaticRegion
      }
    }
  }

  /// Where a saved address keeps its catalog, at a service the address alone names. Folders stay as the address writes them.
  public struct Place: Hashable, Sendable {
    public let service: Service
    public let jurisdiction: Jurisdiction
    public let bucket: String
    public let folder: String

    public init?(serving source: SourceURL) {
      guard let service = Service(serving: source), let url = source.url, let host = url.host(percentEncoded: false)?.lowercased(),
        let jurisdiction = S3CatalogLocation.jurisdiction(of: host, service: service)
      else { return nil }
      var folders = url.path(percentEncoded: true).split(separator: "/").map(String.init)
      let bucket =
        switch service {
        case .amazon(let region): S3CatalogLocation.bucket(of: host, at: "s3.\(region)" + S3CatalogLocation.amazonSuffix)
        case .google: S3CatalogLocation.bucket(of: host, at: S3CatalogLocation.googleHost)
        case .cloudflare: String?.none
        }
      guard let bucket = bucket ?? (folders.isEmpty ? nil : folders.removeFirst()), !bucket.isEmpty else { return nil }
      (self.service, self.jurisdiction, self.bucket, folder) = (service, jurisdiction, bucket, folders.joined(separator: "/"))
    }
  }

  private static let accountLength = 32
  private static let automaticRegion = "auto"
  private static let amazonSuffix = ".amazonaws.com"
  private static let cloudflareSuffix = ".r2.cloudflarestorage.com"
  private static let googleHost = "storage.googleapis.com"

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

  private static func bucket(of host: String, at service: String) -> String? {
    host.hasSuffix("." + service) ? String(host.dropLast(service.count + 1)) : nil
  }

  private static func jurisdiction(of host: String, service: Service) -> Jurisdiction? {
    guard service == .cloudflare else { return .automatic }
    let labels = host.dropLast(cloudflareSuffix.count).split(separator: ".", omittingEmptySubsequences: false).map(String.init)
    guard let account = labels.first, LowerHex.matches(account, lengths: accountLength...accountLength), labels.count <= 2 else { return nil }
    guard labels.count == 2 else { return .automatic }
    return Jurisdiction(rawValue: labels[1]).flatMap { $0 == .automatic ? nil : $0 }
  }

  private static func endpoint(of provider: Provider) throws(S3ConfigurationError) -> URL {
    switch provider {
    case .amazon(let region):
      guard S3Configuration.isValidRegion(region) else { throw .invalidRegion }
      return try endpoint(host: "s3.\(region)" + amazonSuffix)
    case .cloudflare(let account, let jurisdiction):
      let account = account.lowercased()
      guard LowerHex.matches(account, lengths: accountLength...accountLength) else { throw .invalidEndpoint("An account id is \(accountLength) hexadecimal digits.") }
      return try endpoint(host: account + (jurisdiction == .automatic ? "" : ".\(jurisdiction.rawValue)") + cloudflareSuffix)
    case .google: return try endpoint(host: googleHost)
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
    case .cloudflare, .google: automaticRegion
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
