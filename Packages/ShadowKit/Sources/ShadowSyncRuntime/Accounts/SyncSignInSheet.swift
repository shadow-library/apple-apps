import Foundation
import ShadowNetworking
import ShadowSync

/// The sign-in page to show, and how.
public struct SyncSignInPage: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
  public let kind: SyncProviderKind
  public let url: URL
  /// For `ASWebAuthenticationSession.Callback.customScheme`; nothing registers it with the system.
  public let callbackScheme: String
  /// Keeps the browser's own signed-in accounts out of the page, so the owner can choose another one.
  public let isPrivate: Bool

  public var description: String { "SyncSignInPage(\(kind.rawValue))" }

  public var debugDescription: String { description }

  public var customMirror: Mirror { Mirror(self, children: ["kind": kind, "isPrivate": isPrivate], displayStyle: .struct) }
}

public enum SyncSignInSheetError: Error, Equatable {
  /// The owner closed the page, which is no failure.
  case closed
  case offline(URLError)
  case unavailable
}

/// Shows the page in the system's web sign-in session and returns the address it ended at once that reached the callback scheme.
public typealias SyncSignInSheet = @MainActor @Sendable (SyncSignInPage) async throws(SyncSignInSheetError) -> URL

extension SyncDriveAccess {
  /// A whole sign-in: the page in `sheet`, then the account and its tokens saved here. Nil when the owner closed the page or the calling task was cancelled before the page came
  /// back; nothing is saved then, as after any failure.
  @MainActor
  public func signIn(
    _ kind: SyncProviderKind, expecting expected: SyncAccountBinding? = nil, isPrivate: Bool = false, through sheet: SyncSignInSheet
  ) async throws(SyncSignInError) -> StorageAccount? {
    let request = try beginSignIn(kind)
    let callback: URL
    do throws(SyncSignInSheetError) {
      callback = try await sheet(SyncSignInPage(kind: kind, url: request.url, callbackScheme: request.callbackScheme, isPrivate: isPrivate))
    } catch {
      switch error {
      case .closed: return nil
      case .offline(let failure): throw .oauth(.transport(failure))
      case .unavailable: throw .oauth(.underlying("The sign-in page could not be shown."))
      }
    }
    guard !Task.isCancelled else { return nil }
    do throws(SyncSignInError) {
      return try await finishSignIn(request, callback: callback, expecting: expected)
    } catch .oauth(.cancelled) {
      return nil
    }
  }
}
