import ShadowSync

extension SyncDriveAccess {
  /// A drive stays signed in on this device only while the vault syncs with it or a move started here goes to it: every other account is forgotten, whether a pass that was
  /// given up, a disconnect, a move elsewhere or an earlier installation left it. Nothing is forgotten while the saved location or move cannot be read.
  public func signOutUnused(locations: SyncLocationStore) async throws(SyncSignInError) {
    guard !registrations.kinds.isEmpty, let used = locations.settingsInUse() else { return }
    var failure: SyncSignInError?
    for kind in registrations.kinds where !used.contains(where: { $0.kind == kind }) && holdsSignIn(kind) {
      do throws(SyncSignInError) {
        try await signOut(kind)
      } catch {
        failure = failure ?? error
      }
    }
    if let failure { throw failure }
  }

  /// The account a sign-in to `kind` must not replace, since the vault syncs with it or moves to it: each drive has one session on a device, so another account's would cut
  /// the vault off.
  public nonisolated func accountInUse(_ kind: SyncProviderKind, locations: SyncLocationStore) -> SyncAccountBinding? {
    guard case .attached(let location)? = try? locations.load() else { return nil }
    if location.kind == kind { return location.account }
    guard let journal = try? SyncMoveJournalStore(beside: locations).load(), journal.target.kind == kind else { return nil }
    return journal.target.account
  }
}
