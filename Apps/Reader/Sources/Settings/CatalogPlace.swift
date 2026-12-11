import Foundation
import ReaderCore

/// What a saved address says about where its catalog lives. Any other S3 service looks like a web address, since nothing in it names the bucket.
nonisolated enum CatalogPlace: Equatable, Sendable {
  case web
  case bucket(S3CatalogLocation.Place)
  case repository(GitHubCatalogLocation)

  init(_ url: SourceURL) {
    if let place = S3CatalogLocation.Place(serving: url) {
      self = .bucket(place)
    } else if let location = GitHubCatalogLocation(serving: url) {
      self = .repository(location)
    } else {
      self = .web
    }
  }
}

nonisolated extension CatalogS3Form.Provider {
  init(_ service: S3CatalogLocation.Service?) {
    switch service {
    case .amazon: self = .amazon
    case .cloudflare: self = .cloudflare
    case .google: self = .google
    case nil: self = .other
    }
  }

  var name: String {
    switch self {
    case .amazon: String(localized: "Amazon S3", table: "Settings")
    case .cloudflare: String(localized: "Cloudflare R2", table: "Settings")
    case .google: String(localized: "Google Cloud or Firebase", table: "Settings")
    case .other: String(localized: "Other", table: "Settings")
    }
  }
}

nonisolated extension S3CatalogLocation.Jurisdiction {
  var name: String {
    switch self {
    case .automatic: String(localized: "None", table: "Settings")
    case .eu: String(localized: "European Union", table: "Settings")
    case .us: String(localized: "United States", table: "Settings")
    case .fedramp: String(localized: "FedRAMP", table: "Settings")
    }
  }
}
