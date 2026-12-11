import Foundation
import ShadowSyncS3

/// A private catalog UI tests add, open and lose access to. `ReaderUITestCatalogSite` answers it only to this credential, on requests its own client
/// could have sent, and refuses any other as the real host does. Every name, key and token is made up, and `ReaderPrivateCatalogs` in the UI tests
/// repeats what a flow types.
public struct ReaderUITestPrivateCatalog: Sendable {
  struct Refusal: Sendable {
    let status: Int
    let body: String
  }

  public let name: String
  public let address: String
  let formerAddress: String
  let base: String
  let query: String
  let credential: CatalogCredential
  let refusal: Refusal

  func path(of url: String) -> String? {
    guard url.hasPrefix(base), url.hasSuffix(query) else { return nil }
    return String(url.dropFirst(base.count).dropLast(query.count))
  }

  func admits(_ request: URLRequest) -> Bool {
    guard let sent = request.value(forHTTPHeaderField: "Authorization") else { return false }
    let stamp = Date.ISO8601FormatStyle(dateSeparator: .omitted, timeSeparator: .omitted)
    let signedAt = request.value(forHTTPHeaderField: "X-Amz-Date").flatMap { try? Date($0, strategy: stamp) }
    return (try? credential.authorize(request, at: signedAt ?? .now))?.value(forHTTPHeaderField: "Authorization") == sent
  }
}

public enum ReaderUITestPrivateCatalogs {
  public static let r2 = ReaderUITestPrivateCatalog(
    name: "Sample R2 Catalog", address: r2Bucket + "library/", formerAddress: r2Bucket + "old-library/", base: r2Bucket + "library/", query: "",
    credential: madeUpKeys(), refusal: ReaderUITestPrivateCatalog.Refusal(status: 401, body: "<Error><Code>Unauthorized</Code><Message>Unauthorized</Message></Error>"))

  public static let gitHub = ReaderUITestPrivateCatalog(
    name: "Sample GitHub Catalog", address: "https://github.com/sample-owner/sample-novels/tree/main/library/",
    formerAddress: "https://github.com/sample-owner/old-novels/tree/main/library/", base: "https://api.github.com/repos/sample-owner/sample-novels/contents/library/",
    query: "?ref=main", credential: .bearer("made-up-github-token"), refusal: ReaderUITestPrivateCatalog.Refusal(status: 401, body: #"{"message":"Bad credentials"}"#))

  static let all = [r2, gitHub]

  private static let r2Bucket = "https://0123456789abcdef0123456789abcdef.r2.cloudflarestorage.com/sample-novels/"

  private static func madeUpKeys() -> CatalogCredential {
    do {
      return .s3(try S3Credentials(accessKeyID: "made-up-key-id-00000000000000001", secretAccessKey: "made-up-secret-access-key"), region: "auto")
    } catch {
      fatalError("The UI-test storage keys could not be built: \(error)")
    }
  }
}
