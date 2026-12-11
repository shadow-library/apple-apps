import Foundation
import ReaderCore
import ShadowSyncS3

nonisolated struct CatalogS3Form: Equatable, Sendable {
  enum Provider: String, CaseIterable, Sendable {
    case amazon
    case cloudflare
    case google
    case other
  }

  private static let separateAmazonPartitions = ["cn-", "eusc-"]

  /// Keys belong to one service, so they are never carried to another.
  var provider = Provider.amazon {
    didSet { if provider != oldValue { keys = CatalogKeysInput() } }
  }
  var region = ""
  var account = ""
  var jurisdiction = S3CatalogLocation.Jurisdiction.automatic
  var endpoint = ""
  var addressing = S3Configuration.AddressingStyle.path
  var bucket = ""
  var folder = ""
  var keys = CatalogKeysInput()

  var fields: [CatalogField] {
    let place: [CatalogField] =
      switch provider {
      case .amazon: [.region]
      case .cloudflare: [.account]
      case .google: []
      case .other: [.endpoint, .region]
      }
    return place + [.bucket, .folder] + CatalogKeysInput.fields
  }

  var missing: [CatalogField] {
    let place: [(CatalogField, String)] =
      switch provider {
      case .amazon: [(.region, region), (.bucket, bucket)]
      case .cloudflare: [(.account, account), (.bucket, bucket)]
      case .google: [(.bucket, bucket)]
      case .other: [(.endpoint, endpoint), (.region, region), (.bucket, bucket)]
      }
    return place.filter(\.1.trimmed.isEmpty).map(\.0) + keys.missing
  }

  func target() throws(CatalogFieldIssue) -> CatalogTarget {
    let location: S3CatalogLocation
    do throws(S3ConfigurationError) {
      location = try S3CatalogLocation(provider: try place(), bucket: bucket.trimmed, folder: folder.trimmed)
    } catch {
      throw issue(for: error)
    }
    if provider == .amazon, location.region == "auto" { throw .amazonRegion }
    if provider == .amazon, Self.separateAmazonPartitions.contains(where: location.region.hasPrefix) {
      throw CatalogFieldIssue(
        field: .region,
        message: String(localized: "AWS China and the AWS European Sovereign Cloud have their own addresses. Choose Other and enter the endpoint.", table: "Settings"))
    }
    return CatalogTarget(url: location.url, credential: .s3(try keys.credentials(), region: location.region))
  }

  private func place() throws(S3ConfigurationError) -> S3CatalogLocation.Provider {
    switch provider {
    case .amazon: return .amazon(region: region.trimmed)
    case .cloudflare: return .cloudflare(account: account.trimmed, jurisdiction: jurisdiction)
    case .google: return .google
    case .other:
      let typed = endpoint.trimmed
      guard let url = URL(string: typed.contains("://") ? typed : "https://" + typed) else { throw .invalidEndpoint("It is not an address.") }
      return .other(endpoint: url, region: region.trimmed, addressing: addressing)
    }
  }

  private func issue(for error: S3ConfigurationError) -> CatalogFieldIssue {
    switch error {
    case .insecureEndpoint:
      CatalogFieldIssue(
        field: .endpoint, message: String(localized: "The endpoint must start with https://. Plain http:// works only for a server on this computer.", table: "Settings"))
    case .invalidEndpoint where provider == .cloudflare:
      CatalogFieldIssue(
        field: .account, message: String(localized: "Enter the account ID: 32 digits and letters from a to f, shown on the R2 page of your dashboard.", table: "Settings"))
    case .invalidEndpoint:
      CatalogFieldIssue(
        field: .endpoint,
        message: String(localized: "Enter the service’s address, such as https://s3.example.com, with no bucket or path. An IP address needs path-style.", table: "Settings"))
    case .invalidRegion: provider == .amazon ? .amazonRegion : .otherRegion
    case .invalidBucket where provider == .google:
      CatalogFieldIssue(
        field: .bucket,
        message: String(
          localized: "Enter the bucket name: 3 to 63 lowercase letters, digits, dots or hyphens. A bucket with an underscore in its name can’t be used.", table: "Settings"))
    case .invalidBucket:
      CatalogFieldIssue(field: .bucket, message: String(localized: "Enter the bucket name: 3 to 63 lowercase letters, digits, dots or hyphens.", table: "Settings"))
    case .dottedBucketNeedsPathStyle:
      CatalogFieldIssue(field: .bucket, message: String(localized: "A bucket name with dots needs path-style addressing.", table: "Settings"))
    case .invalidKeyPrefix:
      CatalogFieldIssue(
        field: .folder,
        message: String(localized: "A folder uses only letters, digits, dots, hyphens and underscores, separated by slashes.", table: "Settings"))
    case .invalidCredentials: .key(.secretAccessKey)
    }
  }
}
