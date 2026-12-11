import Foundation
import ReaderCore
import ShadowSyncS3

nonisolated struct SourceAccess: Equatable, Sendable {
  let service: S3CatalogLocation.Service?
  let isGitHub: Bool
  let state: CredentialState

  init(url: SourceURL, state: CredentialState) {
    service = S3CatalogLocation.Service(serving: url)
    isGitHub = GitHubCatalogLocation(serving: url) != nil
    self.state = state
  }

  var offersKinds: Bool { !isGitHub && (service == nil || state == .token) }

  var expectedKind: SourceAccessForm.Kind {
    if isGitHub { return .token }
    return switch state {
    case .token: .token
    case .keys: .keys
    case .absent, .elsewhere, .damaged, .unavailable: service == nil ? .token : .keys
    }
  }

  var asksForRegion: Bool { service == nil }

  var savedRegion: String {
    guard case .keys(let region) = state else { return "" }
    return region
  }
}

nonisolated struct SourceAccessForm: Equatable, Sendable {
  enum Kind: String, CaseIterable, Sendable {
    case token
    case keys
  }

  private(set) var chosenKind: Kind?
  var token = ""
  /// Nil until it is typed in, while the region saved with the last keys stands.
  var region: String?
  var keys = CatalogKeysInput()

  func kind(for access: SourceAccess) -> Kind {
    access.offersKinds ? chosenKind ?? access.expectedKind : access.expectedKind
  }

  mutating func choose(_ kind: Kind) {
    self = SourceAccessForm()
    chosenKind = kind
  }

  mutating func forgetTyped() {
    token = ""
    region = nil
    keys = CatalogKeysInput()
  }

  func fields(for access: SourceAccess) -> [CatalogField] {
    switch kind(for: access) {
    case .token: [.token]
    case .keys: (access.asksForRegion ? [.region] : []) + CatalogKeysInput.fields
    }
  }

  func isComplete(for access: SourceAccess) -> Bool {
    switch kind(for: access) {
    case .token: CatalogTokenInput(token).token != nil
    case .keys: missingForKeys(access).isEmpty
    }
  }

  func missingForKeys(_ access: SourceAccess) -> [CatalogField] {
    (region(for: access).isEmpty ? [.region] : []) + keys.missing
  }

  func region(for access: SourceAccess) -> String {
    access.service?.region ?? (region ?? access.savedRegion).trimmed
  }

  func credential(for access: SourceAccess) throws(CatalogFieldIssue) -> CatalogCredential {
    switch kind(for: access) {
    case .token:
      guard let token = CatalogTokenInput(token).token else { throw .token }
      return .bearer(token)
    case .keys:
      let region = region(for: access)
      guard S3Configuration.isValidRegion(region) else { throw .otherRegion }
      return .s3(try keys.credentials(), region: region)
    }
  }
}

extension SourceAccessForm: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
  var description: String { "SourceAccessForm(hasToken: \(!token.isEmpty), \(keys))" }

  var debugDescription: String { description }

  var customMirror: Mirror { Mirror(self, children: ["hasToken": !token.isEmpty, "keys": keys]) }
}
