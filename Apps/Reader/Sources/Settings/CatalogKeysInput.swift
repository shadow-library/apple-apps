import Foundation
import ShadowSyncS3

nonisolated enum CatalogField: Hashable, Sendable {
  case name
  case address
  case region
  case account
  case endpoint
  case bucket
  case folder
  case accessKeyID
  case secretAccessKey
  case owner
  case repository
  case branch
  case token

  var isSecret: Bool { [.accessKeyID, .secretAccessKey, .token].contains(self) }

  /// In English a narrow list joins the labels with commas alone, so they read as labels and not as a sentence; other languages may still add their “and”.
  static func names(_ fields: [CatalogField]) -> String { fields.map(\.label).formatted(.list(type: .and, width: .narrow)) }

  private var label: String {
    switch self {
    case .name: String(localized: "Name", table: "Settings")
    case .address: String(localized: "Address", table: "Settings")
    case .region: String(localized: "Region", table: "Settings")
    case .account: String(localized: "Account ID", table: "Settings")
    case .endpoint: String(localized: "Endpoint", table: "Settings")
    case .bucket: String(localized: "Bucket", table: "Settings")
    case .folder: String(localized: "Folder in the bucket (optional)", table: "Settings")
    case .accessKeyID: String(localized: "Access key ID", table: "Settings")
    case .secretAccessKey: String(localized: "Secret access key", table: "Settings")
    case .owner: String(localized: "Owner", table: "Settings")
    case .repository: String(localized: "Repository", table: "Settings")
    case .branch: String(localized: "Branch", table: "Settings")
    case .token: String(localized: "Access token", table: "Settings")
    }
  }
}

nonisolated struct CatalogFieldIssue: Error, Equatable, Sendable {
  let field: CatalogField
  let message: String

  func message(for field: CatalogField) -> String? { field == self.field ? message : nil }

  static var amazonRegion: CatalogFieldIssue {
    CatalogFieldIssue(field: .region, message: String(localized: "Enter the bucket’s region in lowercase, such as eu-west-1.", table: "Settings"))
  }

  static var otherRegion: CatalogFieldIssue {
    CatalogFieldIssue(field: .region, message: String(localized: "Enter the bucket’s region in lowercase, such as eu-west-1. Some services use auto.", table: "Settings"))
  }

  static var token: CatalogFieldIssue {
    CatalogFieldIssue(field: .token, message: String(localized: "This doesn’t look like an access token.", table: "Settings"))
  }

  static func key(_ field: CatalogField) -> CatalogFieldIssue {
    CatalogFieldIssue(field: field, message: String(localized: "A key is letters, digits and symbols with no spaces.", table: "Settings"))
  }
}

nonisolated struct CatalogKeysInput: Equatable, Sendable {
  private static let cloudflareIDLength = 32

  var accessKeyID = ""
  var secretAccessKey = ""

  static let fields = [CatalogField.accessKeyID, .secretAccessKey]

  var missing: [CatalogField] {
    [(CatalogField.accessKeyID, accessKeyID), (.secretAccessKey, secretAccessKey)].filter(\.1.trimmed.isEmpty).map(\.0)
  }

  /// Cloudflare refuses an access key id of any other length as a malformed request, which says nothing about the key.
  var cloudflareHint: String? {
    let length = accessKeyID.trimmed.count
    guard length > 0, length != Self.cloudflareIDLength else { return nil }
    return String(localized: "Cloudflare’s access key IDs have \(Self.cloudflareIDLength) characters. This one has \(length).", table: "Settings")
  }

  func credentials() throws(CatalogFieldIssue) -> S3Credentials {
    let id = accessKeyID.trimmed
    guard (try? S3Credentials(accessKeyID: id, secretAccessKey: id)) != nil else { throw .key(.accessKeyID) }
    do {
      return try S3Credentials(accessKeyID: id, secretAccessKey: secretAccessKey.trimmed)
    } catch {
      throw .key(.secretAccessKey)
    }
  }
}

extension CatalogKeysInput: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
  var description: String { "CatalogKeysInput(hasAccessKeyID: \(!accessKeyID.isEmpty), hasSecretAccessKey: \(!secretAccessKey.isEmpty))" }

  var debugDescription: String { description }

  var customMirror: Mirror { Mirror(self, children: ["hasAccessKeyID": !accessKeyID.isEmpty, "hasSecretAccessKey": !secretAccessKey.isEmpty]) }
}

extension String {
  nonisolated var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
