import Foundation
import ShadowNetworking
import ShadowSync
import ShadowSyncGoogleDrive
import ShadowSyncOneDrive
import ShadowSyncRuntime
import Testing

@Suite("SyncProviderRegistrations", TestTimeLimit.quick)
struct SyncProviderRegistrationsTests {
  private static let microsoftID = SignInFixture.microsoftID
  private static let redirect = "msauth.com.shadow.apps.test://auth"

  @Test("should read both registrations from plain text and derive Google's redirect address from its client id")
  func parses() throws {
    let registrations = try SyncProviderRegistrations(
      oneDriveClientID: " \(Self.microsoftID.uppercased())\n", oneDriveRedirectURI: Self.redirect, googleDriveClientID: SignInFixture.googleID)

    #expect(registrations.kinds == [.oneDrive, .googleDrive])
    #expect(registrations.oneDrive?.clientID == Self.microsoftID && registrations.oneDrive?.redirectURI.absoluteString == Self.redirect)
    #expect(registrations.oneDrive?.audience == .common)
    #expect(registrations.googleDrive?.redirectURI.absoluteString == "com.googleusercontent.apps.1234-abcd:/oauth2redirect")
  }

  @Test("should leave out a drive whose client id is missing or blank, whatever else is set", arguments: [nil, "", "  "])
  func leavesOutUnregistered(_ blank: String?) throws {
    let none = try SyncProviderRegistrations(oneDriveClientID: blank, oneDriveRedirectURI: Self.redirect, googleDriveClientID: blank)
    #expect(none == .none && none.kinds.isEmpty)
    #expect(none.settings(for: .oneDrive, vaultFolder: SignInFixture.folder) == nil)

    let google = try SyncProviderRegistrations(oneDriveClientID: blank, oneDriveRedirectURI: nil, googleDriveClientID: SignInFixture.googleID)
    #expect(google.kinds == [.googleDrive] && google.oneDrive == nil)
  }

  @Test(
    "should refuse a Google client id of another shape without repeating it",
    arguments: [
      "1234-abcd", ".apps.googleusercontent.com", "1234-ABCD.apps.googleusercontent.com", "abcd.apps.googleusercontent.com", "1234-.apps.googleusercontent.com",
      "1234 abcd.apps.googleusercontent.com", "1234/abcd.apps.googleusercontent.com", "GOCSPX-verysecret", "1234-abcd.apps.googleusercontent.com.example.com",
    ])
  func refusesGoogleClientID(_ clientID: String) throws {
    let error = try #require(throws: SyncRegistrationError.self) { try SyncGoogleDriveRegistration(clientID: clientID) }
    #expect(error == .invalidClientID(.googleDrive))
    #expect(!"\(error) \(error.localizedDescription)".contains(clientID))
  }

  @Test("should refuse a Microsoft client id that is no UUID", arguments: ["client-one", "0f8fad5bd9cb469fa16570867728950e", "Abc8Q~verysecret"])
  func refusesMicrosoftClientID(_ clientID: String) {
    #expect(throws: SyncRegistrationError.invalidClientID(.oneDrive)) { try SyncOneDriveRegistration(clientID: clientID, redirectURI: Self.redirect) }
  }

  @Test(
    "should refuse a redirect address another app could answer",
    arguments: [
      "", "auth", "shadow://auth", "https://example.com/auth", "http://localhost/auth", "com.shadow.apps.Test://auth", "com.shadow.apps.test://auth?x=1",
      "com.shadow.apps.test://auth#x", "com.shadow.apps.test://user:secret@auth", "com.shadow.:/auth",
    ])
  func refusesRedirect(_ redirect: String) {
    #expect(throws: SyncRegistrationError.invalidRedirect(.oneDrive)) { try SyncOneDriveRegistration(clientID: Self.microsoftID, redirectURI: redirect) }
  }

  @Test("should build settings that name the client and the folder and read back as a configuration")
  func buildsSettings() throws {
    let registrations = try SignInFixture.registrations()
    guard case .oneDrive(let oneDrive) = registrations.settings(for: .oneDrive, vaultFolder: SignInFixture.folder),
      case .googleDrive(let google) = registrations.settings(for: .googleDrive, vaultFolder: SignInFixture.folder)
    else {
      Issue.record("both drives are registered")
      return
    }

    #expect(try oneDrive.configuration() == registrations.oneDrive?.configuration(vaultFolder: SignInFixture.folder))
    #expect(try google.configuration() == registrations.googleDrive?.configuration(vaultFolder: SignInFixture.folder))
    #expect(oneDrive.vaultFolder == "Vault" && google.vaultFolder == "Vault")
    for kind in [SyncProviderKind.iCloud, .localFolder, .s3] { #expect(registrations.settings(for: kind, vaultFolder: SignInFixture.folder) == nil) }
  }

  @Test("should refuse a location of another client id and take one that differs only in what this build decides itself")
  func refusesForeignClient() throws {
    let registrations = try SignInFixture.registrations()
    let other = try SyncProviderRegistrations(
      oneDriveClientID: "7c9e6679-7425-40de-944b-e07fc1f90ae7", oneDriveRedirectURI: Self.redirect, googleDriveClientID: "99-zz.apps.googleusercontent.com")
    let variant = try SyncOneDriveRegistration(clientID: Self.microsoftID, redirectURI: "com.shadow.apps.other://auth", audience: .consumers)

    for kind in SignInFixture.kinds {
      let mine = try SignInFixture.settings(kind)
      #expect(registrations.refusal(of: mine) == nil)
      #expect(other.refusal(of: mine) == .unavailable("This build is registered under another client id with \(kind.rawValue)."))
      #expect(SyncProviderRegistrations.none.refusal(of: mine) == .unavailable("This build is not registered with \(kind.rawValue)."))
    }
    #expect(registrations.refusal(of: .oneDrive(variant.settings(vaultFolder: SignInFixture.folder))) == nil)
    #expect(SyncProviderRegistrations.none.refusal(of: RuntimeFixture.iCloud) == nil)
  }

  private static func read(_ clients: Any?) throws -> (registrations: SyncProviderRegistrations, refused: [SyncRegistrationError]) {
    let redirect = try #require(URL(string: "com.shadow.apps.test://onedrive-sign-in"))
    return SyncProviderRegistrations.reading(clients.map { [SyncProviderRegistrations.infoKey: $0] } ?? [:], oneDriveRedirect: redirect)
  }

  @Test
  func shouldReadTheClientIDsOfAnInfoPlist() throws {
    let both = try Self.read([SyncProviderRegistrations.oneDriveKey: Self.microsoftID, SyncProviderRegistrations.googleDriveKey: SignInFixture.googleID])
    #expect(both.registrations.kinds == [.oneDrive, .googleDrive] && both.refused.isEmpty)
    #expect(both.registrations.oneDrive?.redirectURI.absoluteString == "com.shadow.apps.test://onedrive-sign-in")
    let google = try Self.read([SyncProviderRegistrations.googleDriveKey: SignInFixture.googleID])
    #expect(google.registrations.kinds == [.googleDrive] && google.refused.isEmpty)
    for absent in [nil, "text" as Any, [String: String](), [SyncProviderRegistrations.oneDriveKey: ""]] {
      let none = try Self.read(absent)
      #expect(none.registrations == .none && none.refused.isEmpty)
    }
  }

  @Test
  func shouldLeaveOnlyTheDriveOutWhoseClientIDIsNotOne() throws {
    let google = try Self.read([SyncProviderRegistrations.oneDriveKey: "Abc8Q~verysecret", SyncProviderRegistrations.googleDriveKey: SignInFixture.googleID])
    #expect(google.registrations.kinds == [.googleDrive] && google.refused == [.invalidClientID(.oneDrive)])
    let microsoft = try Self.read([SyncProviderRegistrations.oneDriveKey: Self.microsoftID, SyncProviderRegistrations.googleDriveKey: 7])
    #expect(microsoft.registrations.kinds == [.oneDrive] && microsoft.refused == [.invalidClientID(.googleDrive)])
  }
}
