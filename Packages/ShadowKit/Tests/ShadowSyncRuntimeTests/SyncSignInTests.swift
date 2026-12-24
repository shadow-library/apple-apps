import Foundation
import ShadowCore
import ShadowKeychain
import ShadowNetworking
import ShadowSync
import ShadowTestSupport
import Synchronization
import Testing

@testable import ShadowSyncRuntime

@Suite("Sync sign-in", TestTimeLimit.standard)
@MainActor
struct SyncSignInTests {
  /// The system's sign-in page: what it was asked to show, and the answer it comes back with.
  @MainActor
  private final class Pages {
    private(set) var shown: [SyncSignInPage] = []

    func sheet(_ answer: @escaping @MainActor (SyncSignInPage) throws(SyncSignInSheetError) -> URL) -> SyncSignInSheet {
      { page async throws(SyncSignInSheetError) in
        self.shown.append(page)
        return try answer(page)
      }
    }

    func signingIn(_ owner: String) -> SyncSignInSheet {
      sheet { page throws(SyncSignInSheetError) in
        guard let url = try? FakeSignIn.callback(for: page.url, owner: owner) else { throw .unavailable }
        return url
      }
    }

    func answering(_ answer: String) -> SyncSignInSheet {
      sheet { page throws(SyncSignInSheetError) in
        guard let url = try? FakeSignIn.callback(for: page.url, answer: answer) else { throw .unavailable }
        return url
      }
    }
  }

  private static func error(_ body: () async throws -> Void) async throws -> SyncSignInError {
    try await #require(throws: SyncSignInError.self) { try await body() }
  }

  @Test(arguments: SignInFixture.kinds)
  func shouldSignInWithTheAddressThePageComesBackTo(_ kind: SyncProviderKind) async throws {
    let device = try SignInDevice()
    let pages = Pages()

    let account = try await device.access.signIn(kind, isPrivate: true, through: pages.signingIn("ada"))

    #expect(try account == device.access.signedInAccount(kind) && account != nil)
    #expect(try device.account(kind) == .available(SignInFixture.binding(kind, "ada")))
    let page = try #require(pages.shown.first)
    #expect(pages.shown.count == 1 && page.kind == kind && page.isPrivate)
    #expect(page.url.query()?.contains("code_challenge_method=S256") == true)
    #expect(!"\(page)".contains("state") && page.callbackScheme == (kind == .oneDrive ? "msauth.com.shadow.apps.test" : "com.googleusercontent.apps.1234-abcd"))
  }

  @Test(arguments: SignInFixture.kinds)
  func shouldSaveNothingWhenThePageIsClosedDeclinedOrCannotBeReached(_ kind: SyncProviderKind) async throws {
    let device = try SignInDevice()
    let pages = Pages()

    let closed = try await device.access.signIn(kind, through: pages.sheet { _ throws(SyncSignInSheetError) in throw .closed })
    #expect(closed == nil)
    let declined = try await Self.error { _ = try await device.access.signIn(kind, through: pages.answering("error=access_denied")) }
    #expect(declined == .oauth(.accessDenied(description: nil)))
    let offline = try await Self.error {
      _ = try await device.access.signIn(kind, through: pages.sheet { _ throws(SyncSignInSheetError) in throw .offline(URLError(.notConnectedToInternet)) })
    }
    #expect(offline == .oauth(.transport(URLError(.notConnectedToInternet))))
    let unshown = try await Self.error { _ = try await device.access.signIn(kind, through: pages.sheet { _ throws(SyncSignInSheetError) in throw .unavailable }) }
    #expect(unshown.code == "oauth.underlying")

    #expect(try device.account(kind) == .noAccount)
    #expect(device.server.requests.isEmpty)
    #expect(try device.stores.tokens.allKeys().isEmpty)
  }

  @Test
  func shouldRefuseAPageThatAnswersAnotherSignIn() async throws {
    let device = try SignInDevice()
    let stale = try device.access.beginSignIn(.oneDrive)
    let answer = try FakeSignIn.callback(stale, owner: "eve")

    let refused = try await Self.error { _ = try await device.access.signIn(.oneDrive, through: Pages().sheet { _ in answer }) }

    #expect(refused == .oauth(.stateMismatch))
    #expect(try device.account(.oneDrive) == .noAccount)
    #expect(device.server.requests.isEmpty)
  }

  @Test
  func shouldEndTheWaitWhenTheOwnerGivesUpAndIgnoreThePageThatComesBackLater() async throws {
    let device = try SignInDevice()
    let run = SyncSignInRun(drives: device.access)
    let (opened, isOpen) = AsyncStream.makeStream(of: SyncSignInPage.self)
    let (answers, answer) = AsyncStream.makeStream(of: URL.self)
    let late = Task {
      try await run.signIn(.googleDrive) { page async throws(SyncSignInSheetError) in
        isOpen.yield(page)
        for await url in answers { return url }
        throw .closed
      }
    }
    var pages = opened.makeAsyncIterator()
    let page = try #require(await pages.next())
    #expect(run.isRunning)

    run.stop()

    #expect(try await late.value == nil)
    #expect(!run.isRunning)
    answer.yield(try FakeSignIn.callback(for: page.url, owner: "ada"))
    let account = try await run.signIn(.googleDrive, through: Pages().signingIn("bob"))
    #expect(account?.label == "bob@example.com")
    #expect(try device.account(.googleDrive) == .available(SignInFixture.binding(.googleDrive, "bob")))
    #expect(!device.server.requests.contains { $0.form.contains("code-ada") })
  }

  @Test(arguments: SignInFixture.kinds)
  func shouldForgetTheAccountsThatNoLocationAndNoMoveUses(_ kind: SyncProviderKind) async throws {
    let device = try SignInDevice()
    let locations = try device.directory.locationStore()
    let vault = RuntimeFixture.vault("vault-one")
    for signedIn in SignInFixture.kinds { try await device.signIn(signedIn, as: "ada") }
    let binding = SignInFixture.binding(kind, "ada")
    let other = try #require(SignInFixture.kinds.first { $0 != kind })
    try locations.save(SyncLocation(settings: try SignInFixture.settings(kind), vault: vault, account: binding))

    #expect(device.access.accountInUse(kind, locations: locations) == binding)
    #expect(device.access.accountInUse(other, locations: locations) == nil)
    let journal = SyncMoveJournalStore(beside: locations)
    let target = SyncLocation(settings: try SignInFixture.settings(other), vault: vault, account: SignInFixture.binding(other, "ada"))
    try journal.save(.movingOut(from: ReplicaID(UUID()), target: target))
    #expect(device.access.accountInUse(other, locations: locations) == target.account)
    try await device.access.signOutUnused(locations: locations)
    #expect(try device.account(kind) == .available(binding) && device.account(other) == .available(SignInFixture.binding(other, "ada")))

    try journal.clear()
    try await device.access.signOutUnused(locations: locations)
    #expect(try device.account(kind) == .available(binding) && device.account(other) == .noAccount)
    try locations.turnOff()
    try await device.access.signOutUnused(locations: locations)
    #expect(try device.account(kind) == .noAccount)
    #expect(try device.stores.tokens.allKeys().isEmpty)
  }

  @Test
  func shouldForgetNoAccountWhileTheSavedLocationOrMoveCannotBeRead() async throws {
    let device = try SignInDevice()
    let locations = try device.directory.locationStore()
    try await device.signIn(.oneDrive, as: "ada")
    try locations.save(SyncLocation(settings: RuntimeFixture.localFolder("one"), vault: RuntimeFixture.vault("vault-one"), account: nil))
    let journal = SyncMoveJournalStore(beside: locations).url
    try Data("not a move".utf8).write(to: journal)

    #expect(locations.settingsInUse() == nil)
    try await device.access.signOutUnused(locations: locations)
    #expect(try device.account(.oneDrive) == .available(SignInFixture.binding(.oneDrive, "ada")))

    try FileManager.default.removeItem(at: journal)
    try Data(#"{"format":99}"#.utf8).write(to: locations.url)
    #expect(locations.settingsInUse() == nil)
    try Data("damaged".utf8).write(to: locations.url)
    #expect(locations.settingsInUse() == [])
  }

  @Test
  func shouldForgetADamagedAccountToo() async throws {
    let device = try SignInDevice()
    try await device.signIn(.oneDrive, as: "ada")
    try device.stores.tokens.setData(Data("damaged".utf8), forKey: SyncAccountStore.itemName(kind: .oneDrive, clientID: SignInFixture.microsoftID))

    try await device.access.signOutUnused(locations: try device.directory.locationStore())

    #expect(try device.stores.tokens.allKeys().isEmpty)
  }
}
