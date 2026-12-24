import CryptoKit
import Foundation

/// Where a drive's index of its vault folder is kept: one file per account and folder, named by a digest of both, so a provider never starts from what another account's or
/// folder's change feed said. An index only spares a listing, so a file no longer used is deleted without asking.
struct SyncDriveIndex: Sendable {
  private static let domain = "com.shadow.library.shadowsyncruntime.drive-index"
  private static let digestLength = 32

  let directory: URL

  func url(kind: SyncProviderKind, account: SyncAccountBinding, folder: String) -> URL {
    var hasher = SHA256()
    for part in [Self.domain, account.digest, folder] {
      hasher.update(data: Data(part.utf8))
      hasher.update(data: Data([0]))
    }
    let digest = hasher.finalize().map { String(format: "%02x", $0) }.joined().prefix(Self.digestLength)
    return directory.appending(path: "\(Self.prefix(kind))\(digest).json", directoryHint: .notDirectory)
  }

  /// The file for the account and folder now in use, after deleting those of any other: that is when an index is reset.
  func prepare(kind: SyncProviderKind, account: SyncAccountBinding, folder: String) -> URL {
    let url = url(kind: kind, account: account, folder: folder)
    removeAll(kind: kind, but: url)
    return url
  }

  /// Best effort: a file left behind is read again only for the very account and folder it is about.
  func removeAll(kind: SyncProviderKind, but kept: URL? = nil) {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))) ?? []
    for name in names where name.hasPrefix(Self.prefix(kind)) && name.hasSuffix(".json") && name != kept?.lastPathComponent {
      try? FileManager.default.removeItem(at: directory.appending(path: name, directoryHint: .notDirectory))
    }
  }

  private static func prefix(_ kind: SyncProviderKind) -> String {
    "\(kind.rawValue.lowercased())-index-"
  }
}
