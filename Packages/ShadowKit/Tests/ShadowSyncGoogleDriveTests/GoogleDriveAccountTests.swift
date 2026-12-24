import Foundation
import ShadowNetworking
import ShadowSync
import Testing

@testable import ShadowSyncGoogleDrive

@Suite("Google Drive account", TestTimeLimit.quick)
struct GoogleDriveAccountTests {
  private static func account(_ fake: FakeGoogleDrive) async throws -> StorageAccount {
    try await GoogleDriveProvider.account(session: DriveFixture.session(fake, configuration: try DriveFixture.configuration()), transport: fake)
  }

  @Test("should tell the account by the user's permission id and label it with the address, in one request with the session's token")
  func namesTheUser() async throws {
    let fake = FakeGoogleDrive()

    let account = try await Self.account(fake)

    #expect(account.id == "0123456789" && account.label == "ada@example.com")
    #expect(fake.requests.count == 1 && fake.requests.first?.url.host() == FakeGoogleDrive.apiHost)
    #expect(fake.requests.first?.authorization == "Bearer \(FakeGoogleDrive.initialAccessToken)")
  }

  @Test("should label the account with the name when Google withholds the address, and with nothing when it withholds both")
  func labelsWithoutAddress() async throws {
    let fake = FakeGoogleDrive()
    fake.setUser(["permissionId": "1", "displayName": "Ada Example"])
    #expect(try await Self.account(fake).label == "Ada Example")
    fake.setUser(["permissionId": "1"])
    #expect(try await Self.account(fake).label == nil)
  }

  @Test("should renew a rejected token once and ask again")
  func renewsTheToken() async throws {
    let fake = FakeGoogleDrive()
    fake.revokeAccessTokens()

    #expect(try await Self.account(fake).id == "0123456789")

    #expect(fake.requests(.about).count == 2 && fake.tokenRequests == 1)
  }

  @Test(
    "should map a refusal as the provider's own requests do",
    arguments: [
      (FakeGoogleDrive.Fault.status(429, headers: ["Retry-After": "3"]), StorageError.rateLimited(retryAfter: .seconds(3))),
      (.status(403, reason: "insufficientPermissions"), .unauthenticated),
      (.status(503), .unavailable("Google Drive responded with status 503.")),
      (.status(400, reason: "badRequest"), .underlying("Google Drive responded with status 400 (badRequest).")),
      (.transport(.notConnectedToInternet), .unavailable("Google Drive could not be reached (URL error \(URLError.Code.notConnectedToInternet.rawValue)).")),
    ])
  func mapsRefusals(_ fault: FakeGoogleDrive.Fault, _ expected: StorageError) async throws {
    let fake = FakeGoogleDrive()
    fake.inject(fault, on: .about)

    #expect(await DriveFixture.error { _ = try await Self.account(fake) } == expected)
  }

  @Test("should report an ended sign-in and an answer that names no user")
  func mapsOtherFailures() async throws {
    let expired = FakeGoogleDrive()
    expired.revokeAccessTokens()
    expired.setRefreshRejected(true)
    #expect(await DriveFixture.error { _ = try await Self.account(expired) } == .unauthenticated)

    for user in [["displayName": "Ada Example"], ["permissionId": ""]] {
      let unnamed = FakeGoogleDrive()
      unnamed.setUser(user)
      #expect(await DriveFixture.error { _ = try await Self.account(unnamed) } == .underlying("Google Drive returned a malformed account."))
    }
  }
}
