import Foundation
import ShadowNetworking
import ShadowSync

struct DriveAbout: Decodable, Sendable {
  struct User: Decodable, Sendable {
    let permissionId: String?
    let displayName: String?
    let emailAddress: String?
  }

  let user: User?
}

extension GoogleDriveProvider {
  /// The account the session is signed in to, told by the user's permission id, which stays the same when the address changes. The label is the address, or the name where
  /// Google withholds the address. The transport must refuse redirects.
  public static func account(session: OAuthSession, transport: any HTTPTransport = URLSessionTransport()) async throws(StorageError) -> StorageAccount {
    let http = GoogleDriveHTTP(session: session, transport: transport, trustedOrigins: [GoogleDriveConfiguration.apiBaseURL])
    let fields = URLQueryItem(name: "fields", value: "user(permissionId,displayName,emailAddress)")
    let (body, response) = try await http.authorized(URLRequest(url: GoogleDriveConfiguration.apiBaseURL.appending(path: "about").appending(queryItems: [fields])))
    guard (200..<300).contains(response.statusCode) else { throw GoogleDriveFailure.status(response, body: body) }
    guard let user = (try? JSONDecoder().decode(DriveAbout.self, from: body))?.user, let id = user.permissionId else { throw GoogleDriveFailure.malformed("account") }
    guard let account = StorageAccount(id: id, label: user.emailAddress ?? user.displayName) else { throw GoogleDriveFailure.malformed("account") }
    return account
  }
}
