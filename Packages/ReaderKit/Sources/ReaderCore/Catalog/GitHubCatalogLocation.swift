import Foundation
import ShadowCore

public enum GitHubLocationError: ShadowError, Equatable {
  case invalidOwner
  case invalidRepository
  case invalidBranch
  case invalidFolder

  public var code: String {
    switch self {
    case .invalidOwner: "github.invalid_owner"
    case .invalidRepository: "github.invalid_repository"
    case .invalidBranch: "github.invalid_branch"
    case .invalidFolder: "github.invalid_folder"
    }
  }

  public var errorDescription: String? {
    switch self {
    case .invalidOwner: "It is not the name of a GitHub user or organization."
    case .invalidRepository: "It is not the name of a GitHub repository."
    case .invalidBranch: "It is not a name git allows for a branch."
    case .invalidFolder: "The folder is not a plain path inside the repository."
    }
  }
}

/// What an address copied from github.com names. A branch with slashes reads as its first part, since the address does not say where the branch ends.
public struct GitHubAddress: Equatable, Sendable {
  private static let hosts: Set<String> = ["github.com", "www.github.com"]

  public let owner: String
  public let repository: String
  public let branch: String?
  public let folder: String?

  public init?(_ text: String) {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let components = URLComponents(string: text.contains("://") ? text : "https://" + text), let host = components.host?.lowercased(), Self.hosts.contains(host),
      let scheme = components.scheme?.lowercased(), ["https", "http"].contains(scheme), [nil, 443].contains(components.port), components.user == nil,
      components.password == nil
    else { return nil }
    let encoded = components.percentEncodedPath.split(separator: "/")
    let segments = encoded.compactMap { String($0).removingPercentEncoding }
    guard segments.count == encoded.count, segments.count >= 2 else { return nil }
    owner = segments[0]
    repository = GitHubCatalogLocation.withoutGitSuffix(segments[1])
    var place = segments.dropFirst(2)
    switch place.popFirst() {
    case nil:
      (branch, folder) = (nil, nil)
    case "tree":
      guard let branch = place.popFirst() else { return nil }
      if place.last == CatalogOrigin.indexPath { place.removeLast() }
      (self.branch, folder) = (branch, place.joined(separator: "/"))
    case "blob":
      guard let branch = place.popFirst(), place.popLast() != nil else { return nil }
      (self.branch, folder) = (branch, place.joined(separator: "/"))
    default: return nil
    }
  }
}

/// Where a catalog lives in a GitHub repository: the one address its source record keeps, and the contents API its files are read from. The branch is one
/// percent-encoded segment of the address, so the address alone says where the branch ends and the folder begins.
public struct GitHubCatalogLocation: Hashable, Sendable {
  static let host = "api.github.com"
  static let headers = ["Accept": "application/vnd.github.raw+json", "X-GitHub-Api-Version": "2026-03-10"]
  static let fileBytes = 100_000_000
  private static let alphanumerics = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789")
  private static let unreserved = alphanumerics.union(CharacterSet(charactersIn: "-._~"))
  private static let forbiddenInBranch = Set(" ~^:?*[\\".unicodeScalars)
  private static let nameBytes = 1...100
  private static let branchBytes = 1...255

  public let url: SourceURL
  public let owner: String
  public let repository: String
  public let branch: String
  public let folder: String
  let contents: URL
  let query: String

  public init(owner: String, repository: String, branch: String, folder: String = "") throws(GitHubLocationError) {
    let owner = owner.lowercased()
    let repository = Self.withoutGitSuffix(repository).lowercased()
    let folder = folder.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    guard Self.isName(owner, allowing: "-_") else { throw .invalidOwner }
    guard Self.isName(repository, allowing: "-_."), ![".", ".."].contains(repository) else { throw .invalidRepository }
    guard Self.isBranch(branch), let reference = branch.addingPercentEncoding(withAllowedCharacters: Self.unreserved) else { throw .invalidBranch }
    guard folder.isEmpty || CatalogPath(folder) != nil else { throw .invalidFolder }
    let directory = folder.isEmpty ? "" : folder + "/"
    guard let url = SourceURL("https://github.com/\(owner)/\(repository)/tree/\(reference)/\(directory)"),
      let contents = URL(string: "https://\(Self.host)/repos/\(owner)/\(repository)/contents/\(directory)")
    else { throw .invalidFolder }
    self.url = url
    (self.owner, self.repository, self.branch, self.folder) = (owner, repository, branch, folder)
    self.contents = contents
    query = "ref=\(reference)"
  }

  /// Nil for any other address, github.com's own included: those stay plain web addresses.
  public init?(serving source: SourceURL) {
    guard let url = source.url, url.scheme?.lowercased() == "https", url.host(percentEncoded: false)?.lowercased() == "github.com", let address = GitHubAddress(source.text),
      let branch = address.branch, let folder = address.folder, url.path(percentEncoded: true).split(separator: "/").dropFirst(2).first == "tree",
      let location = try? GitHubCatalogLocation(owner: address.owner, repository: address.repository, branch: branch, folder: folder)
    else { return nil }
    self = location
  }

  static func withoutGitSuffix(_ repository: String) -> String {
    repository.lowercased().hasSuffix(".git") ? String(repository.dropLast(".git".count)) : repository
  }

  private static func isName(_ text: String, allowing symbols: String) -> Bool {
    nameBytes.contains(text.utf8.count) && text.unicodeScalars.allSatisfy { alphanumerics.contains($0) || symbols.unicodeScalars.contains($0) }
  }

  /// The rules of `git check-ref-format`.
  private static func isBranch(_ text: String) -> Bool {
    guard branchBytes.contains(text.utf8.count), text != "@", !text.hasSuffix("."), !text.contains(".."), !text.contains("@{") else { return false }
    guard text.unicodeScalars.allSatisfy({ $0.value > 0x20 && $0.value != 0x7F && !forbiddenInBranch.contains($0) }) else { return false }
    return text.split(separator: "/", omittingEmptySubsequences: false).allSatisfy { !$0.isEmpty && !$0.hasPrefix(".") && !$0.hasSuffix(".lock") }
  }
}
