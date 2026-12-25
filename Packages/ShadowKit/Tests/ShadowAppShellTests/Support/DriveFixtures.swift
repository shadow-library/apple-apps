import Foundation
import ShadowCore
import ShadowStore
import ShadowSync
import ShadowSyncRuntime
import ShadowTestSupport
import Synchronization
import Testing

@testable import ShadowAppShell

/// The system's sign-in page: what it was asked to show, and what it comes back with.
@MainActor
final class SignInPages {
  private(set) var shown: [SyncSignInPage] = []

  func signing(in owner: String) -> SyncSignInSheet {
    sheet { page in try FakeSignIn.callback(for: page.url, owner: owner) }
  }

  func answering(_ answer: String) -> SyncSignInSheet {
    sheet { page in try FakeSignIn.callback(for: page.url, answer: answer) }
  }

  func failing(_ error: SyncSignInSheetError) -> SyncSignInSheet {
    sheet { _ in throw error }
  }

  func sheet(_ answer: @escaping @MainActor (SyncSignInPage) async throws -> URL) -> SyncSignInSheet {
    { page async throws(SyncSignInSheetError) in
      self.shown.append(page)
      do {
        return try await answer(page)
      } catch let error as SyncSignInSheetError {
        throw error
      } catch {
        throw .unavailable
      }
    }
  }
}

/// The files both drives keep, in a folder for each account, so what two devices share depends on who is signed in to what.
nonisolated final class DriveFiles: Sendable {
  /// What the drive turns away as signed out, as it does once its owner took the app's access back.
  enum Refusal: Sendable {
    case nothing
    case everything
    /// So a move stops after its copy, when it reads that back.
    case readingChanges
    /// Nothing comes back, as on a connection that loses what is sent, until whoever asked gives up.
    case answering
  }

  private let root = FileManager.default.temporaryDirectory.appending(path: "ShadowAppShellDrives-\(UUID().uuidString)", directoryHint: .isDirectory)
  private let refusal = Mutex(Refusal.nothing)

  func refuse(_ refused: Refusal) {
    refusal.withLock { $0 = refused }
  }

  func folder(_ kind: SyncProviderKind, of owner: String, named name: String = "Sync") -> URL {
    folder(of: DriveFixture.binding(kind, owner), named: name)
  }

  /// The binding differs between the drives too.
  private func folder(of account: SyncAccountBinding, named name: String) -> URL {
    root.appending(path: account.digest, directoryHint: .isDirectory).appending(path: name, directoryHint: .isDirectory)
  }

  func remove() {
    try? FileManager.default.removeItem(at: root)
  }

  /// A drive nobody is signed in to is left to the app's own wiring, which turns it away.
  func override(for wiring: SyncWiring) -> SettingsDevice.Override {
    { [self] settings in
      guard let name = DriveFixture.folder(of: settings), case .available(let binding?) = wiring.drives.account(for: settings) else { return nil }
      return (try? LocalFolderProvider(root: folder(of: binding, named: name))).map { DriveProvider(inner: $0) { [self] in refusal.withLock(\.self) } }
    }
  }
}

nonisolated private struct DriveProvider: StorageProvider {
  let inner: LocalFolderProvider
  let refusal: @Sendable () -> DriveFiles.Refusal

  var capabilities: StorageCapabilities { inner.capabilities }

  func list(prefix: String, after cursor: ListCursor?) async throws(StorageError) -> ListPage {
    try await admit()
    return try await inner.list(prefix: prefix, after: cursor)
  }

  func get(_ key: ObjectKey) async throws(StorageError) -> Data {
    if refusal() == .readingChanges, key.hasPrefix(VaultPath.replicasPrefix) { throw .unauthenticated }
    try await admit()
    return try await inner.get(key)
  }

  func put(_ key: ObjectKey, data: Data, condition: PutCondition) async throws(StorageError) -> PutReceipt {
    try await admit()
    return try await inner.put(key, data: data, condition: condition)
  }

  func delete(_ keys: [ObjectKey]) async throws(StorageError) {
    try await admit()
    try await inner.delete(keys)
  }

  func changeNotices() -> AsyncStream<Void> { inner.changeNotices() }

  private func admit() async throws(StorageError) {
    if refusal() == .answering, (try? await Task.sleep(for: .seconds(600))) == nil { throw .unavailable("cancelled") }
    if refusal() == .everything { throw .unauthenticated }
  }
}

nonisolated enum DriveFixture {
  static let microsoftID = "0f8fad5b-d9cb-469f-a165-70867728950e"
  static let googleID = "1234-abcd.apps.googleusercontent.com"
  static let drives: [SyncProviderKind] = [.oneDrive, .googleDrive]

  static func info(oneDrive: String? = microsoftID, googleDrive: String? = googleID) -> [String: Any] {
    [SyncProviderRegistrations.infoKey: [SyncProviderRegistrations.oneDriveKey: oneDrive, SyncProviderRegistrations.googleDriveKey: googleDrive].compactMapValues(\.self)]
  }

  static func registrations(oneDrive: String? = microsoftID, googleDrive: String? = googleID) -> SyncProviderRegistrations {
    let read = SyncProviderRegistrations.reading(info(oneDrive: oneDrive, googleDrive: googleDrive), oneDriveRedirect: AppIdentity.fixture.oneDriveCallback)
    precondition(read.refused.isEmpty, "the fixture registrations are valid")
    return read.registrations
  }

  static func binding(_ kind: SyncProviderKind, _ owner: String) -> SyncAccountBinding {
    SyncAccountBinding(kind: kind, account: kind == .oneDrive ? "drive-\(owner)" : "id-\(owner)")
  }

  static func folder(of settings: SyncProviderSettings) -> String? {
    switch settings {
    case .oneDrive(let drive): drive.vaultFolder
    case .googleDrive(let drive): drive.vaultFolder
    case .iCloud, .localFolder, .s3: nil
    }
  }

  static func label(_ kind: SyncProviderKind, _ owner: String) -> String {
    kind == .oneDrive ? owner : "\(owner)@example.com"
  }
}

/// A device whose app is registered with both drives and leaves the choice of a storage to its owner.
@MainActor
struct DriveDevice {
  let settings: SettingsDevice
  let server: FakeSignIn
  let files: DriveFiles
  let pages = SignInPages()

  var world: SyncWorld { settings.world }
  var model: SyncSettingsModel { settings.model }
  var drives: SyncDriveAccess { settings.world.wiring.drives }

  static func launch(
    server: FakeSignIn = FakeSignIn(), files: DriveFiles = DriveFiles(), keychain: InMemoryKeychain.Device = InMemoryKeychain().device("mac"), directory: URL? = nil,
    stored: (VaultStore, TrustedClock)? = nil, registrations: SyncProviderRegistrations = DriveFixture.registrations(), cloudKit: CloudKitAccess? = nil
  ) async throws -> DriveDevice {
    let world = try SyncWorld(
      cloudKit: cloudKit, attachesICloudOnFirstUse: false, keychain: keychain, directory: directory, registrations: registrations, signIn: server)
    return DriveDevice(settings: try await SettingsDevice.launch(world, stored: stored, override: files.override(for: world.wiring)), server: server, files: files)
  }

  func isSignedIn(to kind: SyncProviderKind) throws -> Bool {
    try drives.signedInAccount(kind) != nil
  }

  /// Opens a pass, picks the drive and signs in, up to what its folder holds.
  func signIn(to kind: SyncProviderKind, as owner: String) async throws -> SyncConnectModel {
    if model.connect == nil { model.startConnect() }
    let connect = try #require(model.connect)
    await connect.choose(kind)
    await connect.signIn(through: pages.signing(in: owner))
    return connect
  }

  func connect(_ kind: SyncProviderKind, as owner: String, choice: (VaultDiscovery) -> VaultChoice) async throws {
    let connect = try await signIn(to: kind, as: owner)
    guard case .discovered(_, let discovery) = connect.step else {
      Issue.record("the drive was not looked at: \(connect.step), \(String(describing: connect.failure))")
      return
    }
    await connect.attach(choice(discovery))
    #expect(connect.step.isFinished, "\(connect.step), \(String(describing: connect.failure))")
    await model.closeConnect()
  }

  /// Moves the vault to a drive; `givingUp` gives the move up once its copy is there.
  func move(to kind: SyncProviderKind, as owner: String, givingUp: Bool = false) async throws {
    try await SyncWorld.until("the vault is idle") { settings.sync.status == .upToDate }
    await model.refresh()
    model.startMove()
    let connect = try await signIn(to: kind, as: owner)
    guard case .confirmingMove = connect.step else {
      Issue.record("the drive was not offered for the move: \(connect.step), \(String(describing: connect.failure))")
      return
    }
    if givingUp { files.refuse(.readingChanges) }
    await connect.move()
    files.refuse(.nothing)
    #expect(connect.step.isFinished != givingUp, "\(connect.step), \(String(describing: connect.failure))")
    await model.closeConnect()
    guard givingUp else { return }
    model.confirm(.abandonMove)
    await model.abandonMove()
    #expect(model.failure == nil && model.notice == .moveAbandoned, "\(String(describing: model.failure))")
  }

  func attached() throws -> SyncLocation {
    guard case .attached(let location) = try settings.location() else { throw SettingsTestError.notAttached }
    return location
  }

  /// Writes a note and waits until the storage has it.
  func writeUploaded(_ title: String) async throws {
    try await ShellStore.writeNote(title, in: settings.store)
    try await SyncWorld.until("“\(title)” is uploaded") { try await SyncWorld.isUploaded(settings.store) }
  }

  func shutDown() async {
    await settings.shutDown()
    files.remove()
  }
}
