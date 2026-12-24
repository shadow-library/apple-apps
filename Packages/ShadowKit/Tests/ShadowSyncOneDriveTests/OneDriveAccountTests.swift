import Foundation
import ShadowNetworking
import ShadowSync
import ShadowTestSupport
import Testing

@testable import ShadowSyncOneDrive

@Suite("OneDrive account", TestTimeLimit.quick)
struct OneDriveAccountTests {
  private static func account(_ harness: OneDriveHarness) async throws -> StorageAccount {
    try await OneDriveStorageProvider.account(session: harness.session, transport: harness.graph)
  }

  private static func onAppFolder(_ recorded: FakeGraph.Recorded) -> Bool {
    recorded.url.path() == "/v1.0/me/drive/special/approot"
  }

  @Test("should tell the account by the drive of the app folder, in one request to Graph with the session's token")
  func namesTheDrive() async throws {
    let harness = try OneDriveHarness()
    harness.graph.setDrive("b!aBcD-_1", owner: "Ada Example")

    let account = try await Self.account(harness)

    #expect(account.id == "b!aBcD-_1" && account.label == "Ada Example")
    let requests = harness.graph.requests
    #expect(requests.count == 1 && requests.first?.url.absoluteString == "https://graph.microsoft.com/v1.0/me/drive/special/approot?$select=id,parentReference,createdBy")
    #expect(requests.first?.authorization == "Bearer access-0")
  }

  @Test("should read the forms Graph writes one personal drive's id in as the same account", arguments: ["0A1B2C3D4E5F6071", "0a1b2c3d4e5f6071", "A1B2C3D4E5F6071"])
  func normalizesPersonalDrives(_ written: String) async throws {
    let harness = try OneDriveHarness()
    harness.graph.setDrive(written)

    #expect(try await Self.account(harness).id == "0a1b2c3d4e5f6071")
  }

  @Test("should renew a rejected token once and ask again")
  func renewsTheToken() async throws {
    let harness = try OneDriveHarness()
    harness.graph.revokeAccessTokens()

    #expect(try await Self.account(harness).label == nil)

    #expect(harness.graph.requests.count(where: Self.onAppFolder) == 2)
    #expect(try await harness.tokens.load()?.accessToken == "access-1")
  }

  @Test(
    "should map a refusal as the provider's own requests do",
    arguments: [
      (429, StorageError.rateLimited(retryAfter: .seconds(9))),
      (403, .unauthenticated),
      (404, .underlying("Microsoft Graph answered 404 (itemNotFound)")),
      (503, .rateLimited(retryAfter: .seconds(9))),
      (500, .unavailable("Microsoft Graph answered 500 (itemNotFound)")),
    ])
  func mapsRefusals(_ status: Int, _ expected: StorageError) async throws {
    let harness = try OneDriveHarness()
    harness.graph.inject(status: status, headers: ["Retry-After": "9"], body: #"{"error":{"code":"itemNotFound"}}"#, when: Self.onAppFolder)

    #expect(await storageError { _ = try await Self.account(harness) } == expected)
  }

  @Test("should report being offline, a dead sign-in and an answer that names no drive")
  func mapsOtherFailures() async throws {
    let offline = try OneDriveHarness()
    offline.graph.inject(URLError(.notConnectedToInternet), when: Self.onAppFolder)
    #expect(await storageError { _ = try await Self.account(offline) } == .unavailable("network error \(URLError.Code.notConnectedToInternet.rawValue)"))

    let expired = try OneDriveHarness()
    expired.graph.revokeAccessTokens()
    expired.graph.configure { $0.refreshFails = true }
    #expect(await storageError { _ = try await Self.account(expired) } == .unauthenticated)

    for drive in [nil, ""] {
      let unnamed = try OneDriveHarness()
      unnamed.graph.setDrive(drive, owner: "Ada Example")
      #expect(await storageError { _ = try await Self.account(unnamed) } == .underlying("Microsoft Graph did not name the drive of the app folder"))
    }
  }
}
