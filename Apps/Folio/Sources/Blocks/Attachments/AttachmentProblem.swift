import Foundation
import ShadowAppShell

enum AttachmentProblem: Equatable {
  case refused(AttachmentRefusal)
  case failed(PresentedError)
}

extension [AttachmentProblem] {
  private static var listed: Int { 6 }

  /// One alert for everything that was not added.
  var presented: PresentedError? {
    guard let first else { return nil }
    guard count == 1 else {
      return PresentedError(headline: String(localized: "\(count) files were not added.", table: "Blocks"), detail: prefix(Self.listed).map(\.reason).joined(separator: "\n"))
    }
    if case .failed(let error) = first { return error }
    return PresentedError(headline: first.reason, detail: nil)
  }
}

extension AttachmentProblem {
  fileprivate var reason: String {
    switch self {
    case .refused(.tooLarge(let name)): String(localized: "“\(name)” is larger than 64 MB.", table: "Blocks")
    case .refused(.folder(let name)): String(localized: "“\(name)” is a folder. Add the files in it instead.", table: "Blocks")
    case .refused(.unreadable(let name)): String(localized: "“\(name)” could not be read.", table: "Blocks")
    case .refused(.notAPicture(let name)): String(localized: "“\(name)” is not a picture this device can show.", table: "Blocks")
    case .failed(let error): error.headline
    }
  }
}
