import Foundation
import ReaderCore
import ShadowAppShell
import ShadowCore

enum CatalogErrors {
  static func presented(_ error: any Error) -> PresentedError {
    switch error {
    case let catalog as CatalogError:
      if case .store(let store) = catalog { return PresentedError(store) }
      return PresentedError(headline: headline(catalog), detail: catalog.code)
    case let library as LibraryError: return LibraryErrors.presented(library)
    case let shadow as any ShadowError: return PresentedError(headline: PresentedError.genericHeadline, detail: shadow.code)
    default: return PresentedError(error)
    }
  }

  static func isCancellation(_ error: any Error) -> Bool {
    switch error {
    case is CancellationError: true
    case CatalogError.cancelled: true
    case let update as UpdateError: update.isCancellation
    default: false
    }
  }

  /// Whether the answer is on the catalog's own page, where its token or keys are entered.
  static func concernsAccess(_ error: any Error) -> Bool {
    switch error as? CatalogError {
    case .unauthorized, .keyRejected, .signatureRejected, .accessDenied, .wrongRegion, .credentialForAnotherAddress, .tokenMissing, .tokenRejected, .repositoryRefused,
      .invalidToken, .credentials:
      true
    default: false
    }
  }

  static func isOffline(_ error: CatalogError) -> Bool {
    guard case .transport(let transport) = error else { return false }
    return [.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff, .cannotFindHost, .timedOut].contains(transport.code)
  }

  static func headline(_ error: CatalogError) -> String {
    switch error {
    case .invalidSource: String(localized: "This address can’t be used for a catalog.", table: "Browse")
    case .insecureSource: String(localized: "A catalog must use https://, except on this computer.", table: "Browse")
    case .notFound(.index): String(localized: "There’s no catalog at this address.", table: "Browse")
    case .notFound: String(localized: "The catalog no longer has this file.", table: "Browse")
    case .wrongFormat: String(localized: "This address serves something that isn’t a catalog.", table: "Browse")
    case .unsupportedVersion: String(localized: "This catalog needs a newer version of Shadow Reader.", table: "Browse")
    case .unauthorized: String(localized: "The catalog refused access. Check its access token or keys.", table: "Browse")
    case .keyRejected: String(localized: "The storage service doesn’t recognize this access key, or it has expired.", table: "Browse")
    case .signatureRejected: String(localized: "The secret access key was rejected. Make sure it belongs to this access key ID.", table: "Browse")
    case .accessDenied: String(localized: "This access key isn’t allowed to read the catalog. Check its permissions.", table: "Browse")
    case .bucketNotFound: String(localized: "There’s no bucket with this name at this address.", table: "Browse")
    case .wrongRegion: String(localized: "The bucket isn’t in the region given for this catalog.", table: "Browse")
    case .clockSkew: String(localized: "This device’s clock is too far from the storage service’s. Set the date and time automatically.", table: "Browse")
    case .credentialForAnotherAddress:
      String(
        localized: "The token or keys saved for this catalog were for another address, so nothing was sent. Open the catalog in Settings, under Sources.", table: "Browse")
    case .tokenMissing:
      String(localized: "GitHub needs an access token for this catalog, and none is saved on this device. Add one in Settings, under Sources.", table: "Browse")
    case .tokenRejected: String(localized: "GitHub doesn’t accept this access token. It may have expired or been revoked.", table: "Browse")
    case .repositoryRefused:
      String(localized: "GitHub refused to show this repository. Check that the token may read its contents, or try again later.", table: "Browse")
    case .repositoryNotFound:
      String(
        localized: "GitHub found no catalog here. Check the owner, repository, branch and folder, and that the token covers this repository.", table: "Browse")
    case .repositoryMoved: String(localized: "This GitHub repository was renamed or moved. Add the catalog again under its new address.", table: "Browse")
    case .invalidToken: String(localized: "The access token has characters a token can’t contain.", table: "Browse")
    case .credentials: String(localized: "The access credentials couldn’t be read from or saved to this device’s keychain.", table: "Browse")
    case .unavailable: String(localized: "The catalog isn’t available right now. Try again later.", table: "Browse")
    case .transport where isOffline(error): String(localized: "The catalog couldn’t be reached. Check your connection.", table: "Browse")
    case .transport, .unexpectedStatus, .crossOriginRedirect, .tooManyRedirects: String(localized: "The catalog couldn’t be reached.", table: "Browse")
    case .unsafePath, .malformed, .tooLarge, .hashMismatch, .sizeMismatch, .identityMismatch:
      String(localized: "The catalog sent a file that couldn’t be used, so nothing was kept.", table: "Browse")
    case .outOfSpace: String(localized: "There isn’t enough storage left on this device.", table: "Browse")
    case .cancelled: String(localized: "The request was stopped.", table: "Browse")
    case .file, .store: String(localized: "The catalog copy on this device couldn’t be saved.", table: "Browse")
    }
  }
}
