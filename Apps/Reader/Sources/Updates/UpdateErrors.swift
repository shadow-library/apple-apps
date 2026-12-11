import Foundation
import ReaderCore
import ShadowAppShell

enum UpdateErrors {
  static func presented(_ error: any Error) -> PresentedError {
    guard let update = error as? UpdateError else { return CatalogErrors.presented(error) }
    switch update {
    case .catalog(let catalog): return CatalogErrors.presented(catalog)
    case .library(let library): return LibraryErrors.presented(library)
    case .store(let store): return PresentedError(store)
    case .content(.store(let store)), .contentRead(.store(let store)): return PresentedError(store)
    default: return PresentedError(headline: headline(update), detail: update.code)
    }
  }

  /// The words for a saved check failure that trying again cannot mend; the update ledger keeps only its code.
  static func advice(forCode code: String) -> String? {
    guard code == CatalogError.credentialForAnotherAddress.code else { return nil }
    return String(localized: "\(CatalogErrors.headline(.credentialForAnotherAddress)) Code: \(code)", table: "Updates")
  }

  static func headline(_ error: UpdateError) -> String {
    switch error {
    case .sourceNotFound: String(localized: "The catalog this novel comes from isn’t in your library anymore.", table: "Updates")
    case .notInLibrary: String(localized: "This novel isn’t in your library anymore.", table: "Updates")
    case .notInCatalog: String(localized: "The catalog doesn’t list this novel anymore.", table: "Updates")
    case .alreadyRunning: String(localized: "This novel is already being updated.", table: "Updates")
    case .outOfSpace(let needed, _) where needed > 0:
      String(localized: "There isn’t enough storage left. The update needs \(UpdatesText.bytes(needed)).", table: "Updates")
    case .outOfSpace: String(localized: "There isn’t enough storage left for this update.", table: "Updates")
    case .exceedsLimit: String(localized: "This update is larger than your library keeps, so it wasn’t downloaded.", table: "Updates")
    case .bundleMismatch, .downloadMissing, .downloadUnreadable, .bundle:
      String(localized: "A downloaded file couldn’t be used, so your copy wasn’t changed.", table: "Updates")
    case .folderUnavailable: String(localized: "The folder for downloads couldn’t be made.", table: "Updates")
    case .cancelled: String(localized: "The update was stopped. Your copy wasn’t changed.", table: "Updates")
    case .content, .contentRead, .record, .store, .library, .catalog: String(localized: "Your copy of this novel couldn’t be updated.", table: "Updates")
    }
  }
}

enum UpdatesText {
  static func bytes(_ count: Int) -> String {
    Int64(count).formatted(.byteCount(style: .file, spellsOutZero: false))
  }

  static func fraction(_ activity: UpdateActivity) -> Double? {
    guard case .downloading(let received, let total) = activity, total > 0 else { return nil }
    return min(max(Double(received) / Double(total), 0), 1)
  }
}
