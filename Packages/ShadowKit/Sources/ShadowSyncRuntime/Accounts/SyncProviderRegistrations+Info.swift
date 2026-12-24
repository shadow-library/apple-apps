import Foundation

extension SyncProviderRegistrations {
  /// The Info.plist dictionary that holds a build's public client ids, one under `oneDriveKey` and one under `googleDriveKey`; written by `CloudClients` in the project
  /// helpers.
  public static let infoKey = "ShadowCloudClients"
  public static let oneDriveKey = "OneDrive"
  public static let googleDriveKey = "GoogleDrive"

  /// The drives an Info.plist registers a build for. Each is read alone: an id that is not one leaves only its own drive out, and comes back in `refused` for the launch to
  /// report.
  public static func reading(_ info: [String: Any], oneDriveRedirect: URL) -> (registrations: SyncProviderRegistrations, refused: [SyncRegistrationError]) {
    let clients = info[infoKey] as? [String: Any] ?? [:]
    var refused: [SyncRegistrationError] = []
    var registrations = SyncProviderRegistrations.none
    do throws(SyncRegistrationError) {
      let clientID = try clientID(clients[oneDriveKey], .oneDrive)
      let read = try SyncProviderRegistrations(oneDriveClientID: clientID, oneDriveRedirectURI: oneDriveRedirect.absoluteString, googleDriveClientID: nil)
      registrations = SyncProviderRegistrations(oneDrive: read.oneDrive)
    } catch {
      refused.append(error)
    }
    do throws(SyncRegistrationError) {
      let clientID = try clientID(clients[googleDriveKey], .googleDrive)
      let read = try SyncProviderRegistrations(oneDriveClientID: nil, oneDriveRedirectURI: nil, googleDriveClientID: clientID)
      registrations = SyncProviderRegistrations(oneDrive: registrations.oneDrive, googleDrive: read.googleDrive)
    } catch {
      refused.append(error)
    }
    return (registrations, refused)
  }

  private static func clientID(_ value: Any?, _ kind: SyncProviderKind) throws(SyncRegistrationError) -> String? {
    guard let value else { return nil }
    guard let text = value as? String else { throw .invalidClientID(kind) }
    return text
  }
}
