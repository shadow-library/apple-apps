import ShadowSync

/// The sign-in a screen has going, which its owner may give up while the page is still open elsewhere, as a browser window on the Mac is: `stop()` ends the wait at once, and
/// a page that comes back later is ignored.
@MainActor
public final class SyncSignInRun {
  private typealias Outcome = Result<StorageAccount?, SyncSignInError>

  private let drives: SyncDriveAccess
  private var task: Task<Void, Never>?
  private var waiting: CheckedContinuation<Outcome, Never>?

  public init(drives: SyncDriveAccess) {
    self.drives = drives
  }

  public var isRunning: Bool { waiting != nil }

  /// Nil when the owner closed the page or gave the sign-in up.
  public func signIn(
    _ kind: SyncProviderKind, expecting expected: SyncAccountBinding? = nil, isPrivate: Bool = false, through sheet: @escaping SyncSignInSheet
  ) async throws(SyncSignInError) -> StorageAccount? {
    stop()
    let drives = drives
    let outcome = await withCheckedContinuation { waiting in
      self.waiting = waiting
      task = Task {
        let outcome: Outcome
        do throws(SyncSignInError) {
          outcome = .success(try await drives.signIn(kind, expecting: expected, isPrivate: isPrivate, through: sheet))
        } catch {
          outcome = .failure(error)
        }
        guard !Task.isCancelled else { return }
        self.end(outcome)
      }
    }
    return try outcome.get()
  }

  public func stop() {
    task?.cancel()
    end(.success(nil))
  }

  private func end(_ outcome: Outcome) {
    task = nil
    waiting?.resume(returning: outcome)
    waiting = nil
  }
}
