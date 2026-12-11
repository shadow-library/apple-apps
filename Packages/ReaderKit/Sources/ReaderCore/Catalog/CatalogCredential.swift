import Foundation
import ShadowKeychain
import ShadowSyncS3

public enum CatalogCredential: Equatable, Sendable {
  case bearer(String)
  case s3(S3Credentials, region: String)

  var token: String? {
    guard case .bearer(let token) = self else { return nil }
    return token
  }

  func validate() throws(CatalogError) {
    switch self {
    case .bearer(let token): guard CatalogToken.isValid(token) else { throw .invalidToken }
    case .s3(let credentials, let region): _ = try Self.signer(credentials, region: region)
    }
  }

  func authorize(_ request: URLRequest, at date: Date) throws(CatalogError) -> URLRequest {
    switch self {
    case .bearer(let token):
      try validate()
      var authorized = request
      authorized.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
      return authorized
    case .s3(let credentials, let region):
      return try Self.signer(credentials, region: region).sign(request, at: date)
    }
  }

  private static func signer(_ credentials: S3Credentials, region: String) throws(CatalogError) -> S3RequestSigner {
    do {
      return try S3RequestSigner(credentials: credentials, region: region)
    } catch {
      throw .credentials(.encoding("the region cannot be signed for"))
    }
  }
}

extension CatalogCredential: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
  public var description: String {
    switch self {
    case .bearer: "CatalogCredential.bearer(redacted)"
    case .s3: "CatalogCredential.s3(redacted)"
    }
  }

  public var debugDescription: String { description }

  public var customMirror: Mirror { Mirror(self, children: [], displayStyle: .enum) }
}

/// A token is kept as its own text, as every build has kept it, and S3 keys as a JSON object: `{` is not a `b64token` character, so neither reads as the other.
enum StoredCatalogCredential {
  private static let s3 = "s3"
  private static let unreadable = CatalogError.credentials(.decoding("it is not a catalog credential this version reads"))

  private struct Keys: Codable {
    let kind: String
    let accessKeyID: String
    let secretAccessKey: String
    let sessionToken: String?
    let region: String
  }

  static func encode(_ credential: CatalogCredential) throws(CatalogError) -> Data {
    try credential.validate()
    switch credential {
    case .bearer(let token): return Data(token.utf8)
    case .s3(let credentials, let region):
      let keys = Keys(
        kind: s3, accessKeyID: credentials.accessKeyID, secretAccessKey: credentials.secretAccessKey, sessionToken: credentials.sessionToken, region: region)
      guard let data = try? JSONEncoder().encode(keys) else { throw .credentials(.encoding("the keys could not be written")) }
      return data
    }
  }

  static func decode(_ data: Data) throws(CatalogError) -> CatalogCredential {
    guard data.first == UInt8(ascii: "{") else {
      guard let token = String(validating: data, as: UTF8.self), CatalogToken.isValid(token) else { throw unreadable }
      return .bearer(token)
    }
    guard let keys = try? JSONDecoder().decode(Keys.self, from: data), keys.kind == s3, S3Configuration.isValidRegion(keys.region),
      let credentials = try? S3Credentials(accessKeyID: keys.accessKeyID, secretAccessKey: keys.secretAccessKey, sessionToken: keys.sessionToken)
    else { throw unreadable }
    return .s3(credentials, region: keys.region)
  }
}
