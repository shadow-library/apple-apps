import ProjectDescription

/// The public OAuth client ids that signing in to OneDrive and Google Drive needs, written into an app's Info.plist only when the build names them, so the app
/// offers a drive only then. Each app has its own registrations, whose redirects lead back to that app alone.
public enum CloudClients {
  public static let infoPlistKey = "ShadowCloudClients"

  public static var folio: [String: Plist.Value] {
    infoPlist(oneDrive: BuildEnvironment.folioOneDriveClientID, googleDrive: BuildEnvironment.folioGoogleDriveClientID)
  }

  private static func infoPlist(oneDrive: String?, googleDrive: String?) -> [String: Plist.Value] {
    var clients: [String: Plist.Value] = [:]
    if let oneDrive { clients["OneDrive"] = .string(oneDrive) }
    if let googleDrive { clients["GoogleDrive"] = .string(googleDrive) }
    return clients.isEmpty ? [:] : [infoPlistKey: .dictionary(clients)]
  }
}
