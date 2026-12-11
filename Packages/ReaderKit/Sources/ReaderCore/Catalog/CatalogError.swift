import Foundation
import GRDB
import ShadowCore
import ShadowKeychain
import ShadowStore

public enum CatalogDocument: Hashable, Sendable, CustomStringConvertible {
  case index
  case updates
  case shard(String)
  case novel(String)
  case file(String)

  public var description: String {
    switch self {
    case .index: "index.json"
    case .updates: "the updates feed"
    case .shard(let path): "shard \(CatalogText.clipped(path))"
    case .novel(let id): "novel \(CatalogText.clipped(id))"
    case .file(let path): "file \(CatalogText.clipped(path))"
    }
  }
}

public enum CatalogError: ShadowError {
  case invalidSource(String)
  case insecureSource(String)
  case unsafePath(String)
  case wrongFormat(String)
  case unsupportedVersion(Int)
  case malformed(CatalogDocument, String)
  case tooLarge(CatalogDocument, limit: Int)
  case notFound(CatalogDocument)
  case unauthorized(status: Int)
  case keyRejected
  case signatureRejected
  case accessDenied
  case wrongRegion
  case bucketNotFound
  case clockSkew
  case credentialForAnotherAddress
  case tokenMissing
  case tokenRejected
  case repositoryRefused
  case repositoryNotFound
  case repositoryMoved
  case unavailable(status: Int, retryAfter: Duration?)
  case unexpectedStatus(Int)
  case crossOriginRedirect
  case tooManyRedirects
  case hashMismatch(CatalogDocument)
  case sizeMismatch(CatalogDocument, expected: Int, received: Int)
  case identityMismatch(expected: String, found: String)
  case transport(URLError)
  case cancelled
  case invalidToken
  case credentials(SecureStoreError)
  case store(StoreError)
  case file(String)
  case outOfSpace

  public var code: String {
    switch self {
    case .invalidSource: "catalog.invalid_source"
    case .insecureSource: "catalog.insecure_source"
    case .unsafePath: "catalog.unsafe_path"
    case .wrongFormat: "catalog.wrong_format"
    case .unsupportedVersion: "catalog.unsupported_version"
    case .malformed: "catalog.malformed"
    case .tooLarge: "catalog.too_large"
    case .notFound: "catalog.not_found"
    case .unauthorized: "catalog.unauthorized"
    case .keyRejected: "catalog.key_rejected"
    case .signatureRejected: "catalog.signature_rejected"
    case .accessDenied: "catalog.access_denied"
    case .wrongRegion: "catalog.wrong_region"
    case .bucketNotFound: "catalog.bucket_not_found"
    case .clockSkew: "catalog.clock_skew"
    case .credentialForAnotherAddress: "catalog.credential_for_another_address"
    case .tokenMissing: "catalog.token_missing"
    case .tokenRejected: "catalog.token_rejected"
    case .repositoryRefused: "catalog.repository_refused"
    case .repositoryNotFound: "catalog.repository_not_found"
    case .repositoryMoved: "catalog.repository_moved"
    case .unavailable: "catalog.unavailable"
    case .unexpectedStatus: "catalog.unexpected_status"
    case .crossOriginRedirect: "catalog.cross_origin_redirect"
    case .tooManyRedirects: "catalog.too_many_redirects"
    case .hashMismatch: "catalog.hash_mismatch"
    case .sizeMismatch: "catalog.size_mismatch"
    case .identityMismatch: "catalog.identity_mismatch"
    case .transport: "catalog.transport"
    case .cancelled: "catalog.cancelled"
    case .invalidToken: "catalog.invalid_token"
    case .credentials: "catalog.credentials"
    case .store: "catalog.store"
    case .file: "catalog.file"
    case .outOfSpace: "catalog.out_of_space"
    }
  }

  public var errorDescription: String? {
    switch self {
    case .invalidSource(let reason): "The catalog address cannot be used: \(reason)"
    case .insecureSource(let host): "\(host) is not reached over HTTPS, which a catalog requires."
    case .unsafePath(let path): "The catalog names \"\(CatalogText.clipped(path))\", which is not a plain path inside the catalog."
    case .wrongFormat(let format): "The file is \"\(CatalogText.clipped(format))\", not a catalog."
    case .unsupportedVersion(let version): "The catalog is version \(version), which this app cannot read yet."
    case .malformed(let document, let reason): "The catalog's \(document) cannot be read: \(reason)"
    case .tooLarge(let document, let limit): "The catalog's \(document) is larger than \(limit) bytes."
    case .notFound(let document): "The catalog has no \(document)."
    case .unauthorized(let status): "The catalog refused access (status \(status)); check its access token or keys."
    case .keyRejected: "The storage service does not recognize the access key, or it has expired."
    case .signatureRejected: "The storage service rejected the request's signature; the secret access key is likely wrong."
    case .accessDenied: "The storage service denied access; the key may lack permission to read this catalog."
    case .wrongRegion: "The bucket is not in the region saved for this catalog."
    case .bucketNotFound: "The storage service has no bucket with this name at this address."
    case .clockSkew: "This device's clock differs too much from the storage service's clock."
    case .credentialForAnotherAddress: "The token or keys on this device were saved for another address of this catalog, so nothing was sent."
    case .tokenMissing: "GitHub needs an access token, and none is saved for this catalog on this device."
    case .tokenRejected: "GitHub does not accept the access token; it may have expired or been revoked."
    case .repositoryRefused: "GitHub refused to show the repository; the token may lack permission to read its contents."
    case .repositoryNotFound: "GitHub has no catalog at this repository, branch and folder, or the token cannot see the repository."
    case .repositoryMoved: "The GitHub repository was renamed or moved, and its new address is not followed."
    case .unavailable(let status, _): "The catalog is unavailable right now (status \(status))."
    case .unexpectedStatus(let status): "The catalog answered with status \(status)."
    case .crossOriginRedirect: "The catalog redirected outside itself, which is refused."
    case .tooManyRedirects: "The catalog redirected too many times."
    case .hashMismatch(let document): "The \(document) does not match its SHA-256, so it was not kept."
    case .sizeMismatch(let document, let expected, let received): "The \(document) is \(received) bytes, not the \(expected) the catalog lists."
    case .identityMismatch(let expected, let found): "The catalog answered with \(CatalogText.clipped(found)) where \(CatalogText.clipped(expected)) was asked for."
    case .transport(let error): error.localizedDescription
    case .cancelled: "The catalog request was cancelled."
    case .invalidToken: "The access token has characters a token cannot carry."
    case .credentials(let error): error.errorDescription ?? error.code
    case .store(let error): error.errorDescription ?? error.code
    case .file(let reason): "A downloaded file could not be kept: \(reason)"
    case .outOfSpace: "There is not enough storage left to keep the download."
    }
  }

  init(storing error: any Error) {
    switch error {
    case let error as CatalogError: self = error
    case StoreError.aborted(let inner): self.init(storing: inner)
    case let error as StoreError: self = .store(error)
    case let error as DatabaseError: self = .store(.database("SQLite error \(error.extendedResultCode.rawValue): \(error.message ?? "no message")"))
    default: self = .store(.aborted(error))
    }
  }
}
