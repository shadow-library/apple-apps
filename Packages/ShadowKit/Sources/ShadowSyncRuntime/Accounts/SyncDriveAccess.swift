import Foundation
import OSLog
import ShadowCore
import ShadowKeychain
import ShadowNetworking
import ShadowSync
import ShadowSyncGoogleDrive
import ShadowSyncOneDrive

/// OneDrive and Google Drive as this build is registered for them: signing in and out, who is signed in, and the providers. Make one per process, since it holds each
/// drive's one session.
///
/// An account counts as signed in only while both its record and its tokens are in the keychain. Every change removes the record first and saves it last, so a crash on the way
/// leaves nobody signed in and never one account's tokens under another's name.
public actor SyncDriveAccess {
  private static let logger = Logger(category: "SyncDriveAccess")

  public nonisolated let registrations: SyncProviderRegistrations
  public nonisolated let sessions: SyncOAuthSessions
  private nonisolated let stores: SyncSecureStores
  private nonisolated let transport: any HTTPTransport
  private nonisolated let index: SyncDriveIndex
  private var isBusy = false
  private var waiters: [CheckedContinuation<Void, Never>] = []

  /// `directory` is the device's own directory of sync files, beside the saved location and outside every vault; `transport` must not follow redirects.
  public init(registrations: SyncProviderRegistrations, stores: SyncSecureStores, directory: URL, transport: any HTTPTransport = URLSessionTransport()) {
    self.registrations = registrations
    self.stores = stores
    self.transport = transport
    sessions = SyncOAuthSessions(stores: stores, transport: transport)
    index = SyncDriveIndex(directory: directory)
  }

  /// Answers from the keychain alone, so an offline launch still knows who is signed in; tokens the drive no longer takes show only once it is asked.
  public nonisolated func account(for settings: SyncProviderSettings) -> SyncAccountStatus {
    guard registrations.refusal(of: settings) == nil, let client = registrations.client(for: settings.kind) else { return .noAccount }
    do throws(SyncCredentialError) {
      guard let account = try signedIn(settings.kind, client) else { return .noAccount }
      return .available(SyncAccountBinding(kind: settings.kind, account: account.id))
    } catch {
      return error == .unreadable ? .noAccount : .temporarilyUnavailable
    }
  }

  /// The account signed in, its label being for the owner's eyes only: shown on screen, never logged, saved or put in diagnostics.
  public nonisolated func signedInAccount(_ kind: SyncProviderKind) throws(SyncCredentialError) -> StorageAccount? {
    guard let client = registrations.client(for: kind) else { return nil }
    return try signedIn(kind, client)
  }

  /// A drive for `settings` with its session and the index of the account signed in now; `unauthenticated` when nobody is. A location saved under another client id than this
  /// build's is refused, and its own redirect address or audience is never used.
  public nonisolated func provider(for settings: SyncProviderSettings) throws(StorageError) -> any StorageProvider {
    if let refusal = registrations.refusal(of: settings) { throw refusal }
    switch settings {
    case .oneDrive(let settings):
      guard let configuration = registrations.oneDrive?.configuration(vaultFolder: try folder(settings.vaultFolder)) else { throw .unauthenticated }
      let account = try currentAccount(.oneDrive, configuration.oauth)
      return try OneDriveStorageProvider(
        configuration: configuration, session: sessions.session(kind: .oneDrive, configuration: configuration.oauth, account: account), transport: transport,
        stateStore: FileOneDriveStateStore(url: index.prepare(kind: .oneDrive, account: account, folder: settings.vaultFolder)))
    case .googleDrive(let settings):
      guard let configuration = registrations.googleDrive?.configuration(vaultFolder: try folder(settings.vaultFolder)) else { throw .unauthenticated }
      let account = try currentAccount(.googleDrive, configuration.oauth)
      return GoogleDriveProvider(
        configuration: configuration, session: sessions.session(kind: .googleDrive, configuration: configuration.oauth, account: account),
        stateStore: GoogleDriveFileStateStore(fileURL: index.prepare(kind: .googleDrive, account: account, folder: settings.vaultFolder)), transport: transport)
    case .iCloud, .localFolder, .s3:
      throw .unavailable("\(settings.kind.rawValue) is not a drive to sign in to.")
    }
  }

  public nonisolated func beginSignIn(_ kind: SyncProviderKind) throws(SyncSignInError) -> SyncSignInRequest {
    guard let configuration = registrations.client(for: kind), let scheme = configuration.redirectURI.scheme else { throw .notRegistered(kind) }
    let client = OAuthClient(configuration: configuration, transport: transport)
    do {
      let request = try client.beginAuthorization()
      return SyncSignInRequest(kind: kind, url: request.url, callbackScheme: scheme, client: client, pending: request.pending)
    } catch {
      throw .oauth(error)
    }
  }

  /// Completes the sign-in the callback answers. `expected` is the account of the location to sign in to again: any other one is refused before anything is saved, and whoever
  /// was signed in stays so, as after every failure to reach the drive.
  @discardableResult
  public func finishSignIn(_ request: SyncSignInRequest, callback: URL, expecting expected: SyncAccountBinding? = nil) async throws(SyncSignInError) -> StorageAccount {
    let kind = request.kind
    let tokens: PendingTokenStore
    do {
      tokens = PendingTokenStore(try await request.client.completeAuthorization(callback: callback, pending: request.pending))
    } catch {
      throw .oauth(error)
    }
    let account: StorageAccount
    do {
      account = try await Self.account(kind, session: OAuthSession(client: request.client, store: tokens), transport: transport)
    } catch {
      throw .storage(error)
    }
    let binding = SyncAccountBinding(kind: kind, account: account.id)
    guard expected == nil || expected == binding else { throw .otherAccount }
    guard let final = await tokens.tokens else { throw .oauth(.notSignedIn) }
    await acquire()
    defer { release() }
    try await save(account, binding, final, kind: kind, client: request.client.configuration)
    Self.logger.info("Signed in kind=\(kind.rawValue, privacy: .public)")
    return account
  }

  /// Forgets the account, its tokens and its index here; the drive keeps its files, and other devices their sign-ins. Nothing tells the drive.
  public func signOut(_ kind: SyncProviderKind) async throws(SyncSignInError) {
    guard let client = registrations.client(for: kind) else { throw .notRegistered(kind) }
    await acquire()
    defer { release() }
    do {
      try stores.accounts.remove(kind: kind, clientID: client.clientID)
    } catch {
      throw .credentials(error)
    }
    do {
      try await sessions.signOut(kind: kind, configuration: client)
    } catch {
      throw .oauth(error)
    }
    index.removeAll(kind: kind)
    Self.logger.info("Signed out kind=\(kind.rawValue, privacy: .public)")
  }

  /// Whether anything of a sign-in is kept, a damaged or half-saved one included.
  nonisolated func holdsSignIn(_ kind: SyncProviderKind) -> Bool {
    guard let client = registrations.client(for: kind) else { return false }
    let tokens = try? stores.tokens.data(forKey: KeychainOAuthTokenStore.itemName(kind: kind, clientID: client.clientID))
    do throws(SyncCredentialError) {
      return try stores.accounts.load(kind: kind, clientID: client.clientID) != nil || tokens != nil
    } catch {
      return error == .unreadable || tokens != nil
    }
  }

  private func save(
    _ account: StorageAccount, _ binding: SyncAccountBinding, _ tokens: OAuthTokens, kind: SyncProviderKind, client: OAuthClientConfiguration
  ) async throws(SyncSignInError) {
    do {
      try stores.accounts.remove(kind: kind, clientID: client.clientID)
    } catch {
      throw .credentials(error)
    }
    do {
      try await sessions.signIn(as: binding, with: tokens, kind: kind, configuration: client)
    } catch {
      throw .oauth(error)
    }
    do {
      try stores.accounts.save(account, kind: kind, clientID: client.clientID)
    } catch {
      throw .credentials(error)
    }
  }

  private nonisolated func signedIn(_ kind: SyncProviderKind, _ client: OAuthClientConfiguration) throws(SyncCredentialError) -> StorageAccount? {
    guard let account = try stores.accounts.load(kind: kind, clientID: client.clientID) else { return nil }
    do {
      return try stores.tokens.data(forKey: KeychainOAuthTokenStore.itemName(kind: kind, clientID: client.clientID)) == nil ? nil : account
    } catch {
      throw SyncCredentialError(error)
    }
  }

  private nonisolated func currentAccount(_ kind: SyncProviderKind, _ client: OAuthClientConfiguration) throws(StorageError) -> SyncAccountBinding {
    do throws(SyncCredentialError) {
      if let account = try signedIn(kind, client) { return SyncAccountBinding(kind: kind, account: account.id) }
    } catch {
      guard error == .unreadable else { throw .unavailable("The account signed in cannot be read (\(error.code)).") }
    }
    throw .unauthenticated
  }

  private nonisolated func folder(_ name: String) throws(StorageError) -> VaultFolderName {
    guard let folder = VaultFolderName(name) else { throw .unavailable("The saved vault folder name is not valid.") }
    return folder
  }

  private static func account(_ kind: SyncProviderKind, session: OAuthSession, transport: any HTTPTransport) async throws(StorageError) -> StorageAccount {
    switch kind {
    case .oneDrive: try await OneDriveStorageProvider.account(session: session, transport: transport)
    case .googleDrive: try await GoogleDriveProvider.account(session: session, transport: transport)
    case .iCloud, .localFolder, .s3: throw .unavailable("\(kind.rawValue) is not a drive to sign in to.")
    }
  }

  private func acquire() async {
    while isBusy { await withCheckedContinuation { waiters.append($0) } }
    isBusy = true
  }

  private func release() {
    isBusy = false
    guard !waiters.isEmpty else { return }
    waiters.removeFirst().resume()
  }
}
