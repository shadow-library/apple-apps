import Foundation
import ShadowNetworking
import ShadowSync

struct GraphAppFolder: Decodable {
  struct Parent: Decodable {
    let driveId: String?
  }

  struct Creator: Decodable {
    struct User: Decodable {
      let displayName: String?
    }

    let user: User?
  }

  let parentReference: Parent?
  let createdBy: Creator?
}

extension OneDriveStorageProvider {
  private static let personalDriveIDLength = 16

  /// The account the session is signed in to, told by the id of the drive that holds the app folder: the app's scope reaches nothing about the user but that. The label is
  /// the name Graph gives as the folder's creator, when it gives one. The transport must not follow redirects.
  public static func account(
    session: OAuthSession, transport: any HTTPTransport, now: @escaping @Sendable () -> Date = { Date() }
  ) async throws(StorageError) -> StorageAccount {
    let client = GraphClient(base: OneDriveConfiguration.graphBaseURL, session: session, transport: transport, now: now)
    guard let url = client.url(OneDrivePaths.appFolder) else { throw .underlying("the OneDrive app folder address cannot be built") }
    let response = try await client.authorized(URLRequest(url: url))
    guard response.isSuccess else { throw client.failure(response) }
    guard let folder = try? JSONDecoder().decode(GraphAppFolder.self, from: response.body), let drive = folder.parentReference?.driveId,
      let account = StorageAccount(id: normalized(drive), label: folder.createdBy?.user?.displayName)
    else { throw .underlying("Microsoft Graph did not name the drive of the app folder") }
    return account
  }

  /// A personal drive's id is up to 16 hexadecimal digits, which Graph writes in either case and at times without a leading zero; any other id is taken as it is.
  static func normalized(_ driveID: String) -> String {
    guard !driveID.isEmpty, driveID.utf8.count <= personalDriveIDLength, driveID.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return driveID }
    return String(repeating: "0", count: personalDriveIDLength - driveID.utf8.count) + driveID.lowercased()
  }
}
