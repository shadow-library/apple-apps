import FolioCore
import Foundation
import ShadowAppShell
import ShadowCore
import ShadowStore

/// Turns the core's errors into words. An area with codes of its own passes their headlines; the code stays visible as the detail either way.
enum FolioErrors {
  typealias Headline = @Sendable (FolioError.Code) -> String?

  static func presented(_ error: any Error, headline: Headline = { _ in nil }) -> PresentedError {
    guard let folio = error as? FolioError else {
      if let shadow = error as? any ShadowError, !(error is StoreError) { return PresentedError(headline: PresentedError.genericHeadline, detail: shadow.code) }
      return PresentedError(error)
    }
    return PresentedError(headline: headline(folio.reason) ?? common(folio.reason) ?? PresentedError.genericHeadline, detail: folio.code)
  }

  private static func common(_ code: FolioError.Code) -> String? {
    switch code {
    case .absent: String(localized: "This isn’t in your workspace anymore.", table: "App")
    case .newerVault: String(localized: "A newer version of Shadow Folio wrote this workspace. Update the app to open it.", table: "App")
    case .store: PresentedError.storeHeadline
    case .blobTooLarge: String(localized: "Files can be up to 64 MB.", table: "App")
    case .blob, .blobAbsent: String(localized: "The attachment could not be read or saved.", table: "App")
    default: nil
    }
  }
}
