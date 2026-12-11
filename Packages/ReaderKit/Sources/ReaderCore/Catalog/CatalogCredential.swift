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

/// A credential and the one address it may be used for. A source record syncs, so its address can change under a credential that stays on this device.
public struct BoundCatalogCredential: Equatable, Sendable {
  let credential: CatalogCredential
  let address: SourceURL

  public init(_ credential: CatalogCredential, to address: SourceURL) {
    self.credential = credential
    self.address = address
  }

  public func credential(for address: SourceURL) throws(CatalogError) -> CatalogCredential {
    guard address == self.address else { throw .credentialForAnotherAddress }
    return credential
  }
}

extension BoundCatalogCredential: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
  public var description: String { "BoundCatalogCredential(redacted)" }

  public var debugDescription: String { description }

  public var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}

/// Items are JSON naming the address. Builds before that kept a token as its own text, which `{` never starts, and S3 keys as JSON with a `kind`; those
/// builds refuse an item without one, so they send nothing.
enum StoredCatalogCredential: Equatable {
  case bound(BoundCatalogCredential)
  case unbound(CatalogCredential)

  private static let unreadable = CatalogError.credentials(.decoding("it is not a catalog credential this version reads"))

  private struct Keys: Codable {
    let accessKeyID: String
    let secretAccessKey: String
    let sessionToken: String?
    let region: String

    var credential: CatalogCredential? {
      guard S3Configuration.isValidRegion(region),
        let credentials = try? S3Credentials(accessKeyID: accessKeyID, secretAccessKey: secretAccessKey, sessionToken: sessionToken)
      else { return nil }
      return .s3(credentials, region: region)
    }
  }

  private struct Item: Codable {
    let address: String
    var token: String?
    var keys: Keys?

    var credential: CatalogCredential? {
      switch (token, keys) {
      case (let token?, nil): CatalogToken.isValid(token) ? .bearer(token) : nil
      case (nil, let keys?): keys.credential
      default: nil
      }
    }
  }

  private struct Outline: Decodable {
    enum CodingKeys: CodingKey {
      case address, kind
    }

    let namesAddress: Bool
    let kind: String?

    init(from decoder: any Decoder) throws {
      let members = try decoder.container(keyedBy: CodingKeys.self)
      namesAddress = members.contains(.address)
      kind = try members.decodeIfPresent(String.self, forKey: .kind)
    }
  }

  static func encode(_ saved: BoundCatalogCredential) throws(CatalogError) -> Data {
    try saved.credential.validate()
    var item = Item(address: saved.address.text)
    switch saved.credential {
    case .bearer(let token): item.token = token
    case .s3(let credentials, let region):
      item.keys = Keys(
        accessKeyID: credentials.accessKeyID, secretAccessKey: credentials.secretAccessKey, sessionToken: credentials.sessionToken, region: region)
    }
    guard let data = try? JSONEncoder().encode(item) else { throw .credentials(.encoding("the credential could not be written")) }
    return data
  }

  /// An item that names an address is bound to it or unreadable, never unbound.
  init(decoding data: Data) throws(CatalogError) {
    guard data.first == UInt8(ascii: "{") else {
      guard let token = String(validating: data, as: UTF8.self), CatalogToken.isValid(token) else { throw Self.unreadable }
      self = .unbound(.bearer(token))
      return
    }
    let decoder = JSONDecoder()
    guard let outline = try? decoder.decode(Outline.self, from: data) else { throw Self.unreadable }
    if outline.namesAddress {
      guard let item = try? decoder.decode(Item.self, from: data), let address = SourceURL(item.address), let credential = item.credential else { throw Self.unreadable }
      self = .bound(BoundCatalogCredential(credential, to: address))
    } else {
      guard outline.kind == "s3", let credential = (try? decoder.decode(Keys.self, from: data))?.credential else { throw Self.unreadable }
      self = .unbound(credential)
    }
  }
}
