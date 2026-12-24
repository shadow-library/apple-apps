import Foundation
import ShadowNetworking
import ShadowSync
import ShadowSyncGoogleDrive
import ShadowSyncOneDrive

/// A public client registered with Microsoft: its id is no secret and it has none, so a sign-in rests on PKCE and the redirect address.
public struct SyncOneDriveRegistration: Sendable, Hashable {
  public let clientID: String
  public let redirectURI: URL
  public let audience: OneDriveConfiguration.Audience

  /// `clientID` is the application id, a UUID; `redirectURI` has a scheme of the app's own, in reverse domain name form, which nothing needs to register with the system.
  public init(clientID: String, redirectURI: String, audience: OneDriveConfiguration.Audience = .common) throws(SyncRegistrationError) {
    guard let id = UUID(uuidString: clientID) else { throw .invalidClientID(.oneDrive) }
    self.clientID = id.uuidString.lowercased()
    self.redirectURI = try SyncRedirect.parse(redirectURI, kind: .oneDrive)
    self.audience = audience
  }

  public func configuration(vaultFolder: VaultFolderName) -> OneDriveConfiguration {
    guard let configuration = try? OneDriveConfiguration(clientID: clientID, redirectURI: redirectURI, vaultFolder: vaultFolder, audience: audience) else {
      preconditionFailure("a parsed OneDrive registration is valid")
    }
    return configuration
  }

  public func settings(vaultFolder: VaultFolderName) -> SyncOneDriveSettings {
    SyncOneDriveSettings(configuration(vaultFolder: vaultFolder))
  }
}

/// A public client registered with Google as an iOS app, the type that has no secret and whose redirect address is its client id reversed.
public struct SyncGoogleDriveRegistration: Sendable, Hashable {
  static let clientIDSuffix = ".apps.googleusercontent.com"
  static let redirectSchemePrefix = "com.googleusercontent.apps."
  static let redirectPath = "/oauth2redirect"

  public let clientID: String
  public let redirectURI: URL

  public init(clientID: String) throws(SyncRegistrationError) {
    let name = clientID.dropLast(Self.clientIDSuffix.count)
    guard clientID.hasSuffix(Self.clientIDSuffix), name.first?.isNumber == true, name.last != "-", name.utf8.allSatisfy(Self.isAllowed) else {
      throw .invalidClientID(.googleDrive)
    }
    self.clientID = clientID
    redirectURI = try SyncRedirect.parse("\(Self.redirectSchemePrefix)\(name):\(Self.redirectPath)", kind: .googleDrive)
  }

  public func configuration(vaultFolder: VaultFolderName) -> GoogleDriveConfiguration {
    guard let configuration = try? GoogleDriveConfiguration(clientID: clientID, redirectURI: redirectURI, vaultFolder: vaultFolder) else {
      preconditionFailure("a parsed Google Drive registration is valid")
    }
    return configuration
  }

  public func settings(vaultFolder: VaultFolderName) -> SyncGoogleDriveSettings {
    SyncGoogleDriveSettings(configuration(vaultFolder: vaultFolder))
  }

  private static func isAllowed(_ byte: UInt8) -> Bool {
    switch byte {
    case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "-"): true
    default: false
    }
  }
}

/// The drives this build can sign in to. A build without a registration for one offers it nowhere, and one with none at all is what every app is until its owner
/// registers it.
public struct SyncProviderRegistrations: Sendable, Hashable {
  public static let none = SyncProviderRegistrations()

  public let oneDrive: SyncOneDriveRegistration?
  public let googleDrive: SyncGoogleDriveRegistration?

  public init(oneDrive: SyncOneDriveRegistration? = nil, googleDrive: SyncGoogleDriveRegistration? = nil) {
    self.oneDrive = oneDrive
    self.googleDrive = googleDrive
  }

  /// Reads what a build setting or an Info.plist holds: a missing or blank client id is a drive the build is not registered for, and any other one must be valid.
  /// Google's redirect address follows from its client id.
  public init(oneDriveClientID: String?, oneDriveRedirectURI: String?, googleDriveClientID: String?) throws(SyncRegistrationError) {
    let trimmed = { (text: String?) in (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
    let (microsoft, google) = (trimmed(oneDriveClientID), trimmed(googleDriveClientID))
    oneDrive = microsoft.isEmpty ? nil : try SyncOneDriveRegistration(clientID: microsoft, redirectURI: trimmed(oneDriveRedirectURI))
    googleDrive = google.isEmpty ? nil : try SyncGoogleDriveRegistration(clientID: google)
  }

  /// The kinds an owner signs in to with this build.
  public var kinds: [SyncProviderKind] {
    (oneDrive == nil ? [] : [.oneDrive]) + (googleDrive == nil ? [] : [.googleDrive])
  }

  /// Nil for a kind that takes no registration or that this build has none for.
  public func settings(for kind: SyncProviderKind, vaultFolder: VaultFolderName) -> SyncProviderSettings? {
    switch kind {
    case .oneDrive: oneDrive.map { .oneDrive($0.settings(vaultFolder: vaultFolder)) }
    case .googleDrive: googleDrive.map { .googleDrive($0.settings(vaultFolder: vaultFolder)) }
    case .iCloud, .localFolder, .s3: nil
    }
  }

  /// Why this build cannot use a location another build saved or another device moved to: with another registration there is no sign-in for it here, and the storage itself
  /// shows each registration a folder of its own. Nil for a kind that takes no registration.
  public func refusal(of settings: SyncProviderSettings) -> StorageError? {
    let (clientID, registered): (String, String?)
    switch settings {
    case .oneDrive(let settings): (clientID, registered) = (settings.clientID, oneDrive?.clientID)
    case .googleDrive(let settings): (clientID, registered) = (settings.clientID, googleDrive?.clientID)
    case .iCloud, .localFolder, .s3: return nil
    }
    guard clientID != registered else { return nil }
    return .unavailable("This build is \(registered == nil ? "not registered with" : "registered under another client id with") \(settings.kind.rawValue).")
  }

  func client(for kind: SyncProviderKind) -> OAuthClientConfiguration? {
    guard let folder = VaultFolderName("vault") else { preconditionFailure("the placeholder vault folder is valid") }
    switch kind {
    case .oneDrive: return oneDrive?.configuration(vaultFolder: folder).oauth
    case .googleDrive: return googleDrive?.configuration(vaultFolder: folder).oauth
    case .iCloud, .localFolder, .s3: return nil
    }
  }
}

enum SyncRedirect {
  /// A scheme of the app's own is what the system's sign-in sheet hands back to the app that opened it, without any other app being able to claim it.
  static func parse(_ text: String, kind: SyncProviderKind) throws(SyncRegistrationError) -> URL {
    guard let url = URL(string: text), let scheme = url.scheme, scheme == scheme.lowercased(), scheme.contains("."), !scheme.hasSuffix("."), url.user() == nil,
      url.password() == nil, url.query() == nil, url.fragment() == nil
    else { throw .invalidRedirect(kind) }
    return url
  }
}
