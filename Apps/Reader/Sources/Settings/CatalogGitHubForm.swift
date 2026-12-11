import Foundation
import ReaderCore

nonisolated struct CatalogGitHubForm: Equatable, Sendable {
  static let fields = [CatalogField.owner, .repository, .branch, .folder, .token]

  var owner = ""
  var repository = ""
  var branch = "main"
  var folder = ""
  var token = ""

  var spread: CatalogGitHubForm {
    guard let pasted = [repository, owner].lazy.compactMap(Self.pasted).first else { return self }
    var form = self
    (form.owner, form.repository) = (pasted.owner, pasted.repository)
    if let branch = pasted.branch { form.branch = branch }
    if let folder = pasted.folder { form.folder = folder }
    return form
  }

  var missing: [CatalogField] {
    let form = spread
    return [(CatalogField.owner, form.owner), (.repository, form.repository), (.branch, form.branch), (.token, form.token)].filter(\.1.trimmed.isEmpty).map(\.0)
  }

  func target() throws(CatalogFieldIssue) -> CatalogTarget {
    let form = spread
    let location: GitHubCatalogLocation
    do throws(GitHubLocationError) {
      location = try GitHubCatalogLocation(
        owner: form.owner.trimmed, repository: form.repository.trimmed, branch: form.branch.trimmed, folder: form.folder.trimmed)
    } catch {
      throw Self.issue(for: error)
    }
    guard let token = CatalogTokenInput(form.token).token else { throw .token }
    return CatalogTarget(url: location.url, credential: .bearer(token))
  }

  private typealias Place = (owner: String, repository: String, branch: String?, folder: String?)

  private static func pasted(_ text: String) -> Place? {
    if let address = GitHubAddress(text) { return (address.owner, address.repository, address.branch, address.folder) }
    let names = text.trimmed.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
    guard names.count == 2, names.allSatisfy({ !$0.isEmpty }) else { return nil }
    return (names[0], names[1], nil, nil)
  }

  private static func issue(for error: GitHubLocationError) -> CatalogFieldIssue {
    switch error {
    case .invalidOwner:
      CatalogFieldIssue(
        field: .owner, message: String(localized: "Enter the user or organization the repository belongs to, as it appears in the repository’s address.", table: "Settings"))
    case .invalidRepository:
      CatalogFieldIssue(field: .repository, message: String(localized: "Enter the repository’s name, or paste its address from github.com.", table: "Settings"))
    case .invalidBranch: CatalogFieldIssue(field: .branch, message: String(localized: "This isn’t a branch name. Most repositories use main.", table: "Settings"))
    case .invalidFolder:
      CatalogFieldIssue(
        field: .folder, message: String(localized: "A folder uses only letters, digits, dots, hyphens, underscores and tildes (~), separated by slashes.", table: "Settings"))
    }
  }
}

extension CatalogGitHubForm: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
  var description: String { "CatalogGitHubForm(hasRepository: \(!repository.isEmpty), hasToken: \(!token.isEmpty))" }

  var debugDescription: String { description }

  var customMirror: Mirror { Mirror(self, children: ["hasRepository": !repository.isEmpty, "hasToken": !token.isEmpty]) }
}
