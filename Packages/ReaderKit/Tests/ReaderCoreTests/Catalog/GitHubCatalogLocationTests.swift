import Foundation
import ShadowTestSupport
import Testing

@testable import ReaderCore

@Suite("GitHubCatalogLocation", TestTimeLimit.quick)
struct GitHubCatalogLocationTests {
  private typealias Location = GitHubCatalogLocation
  private typealias F = CatalogFixtures

  private static func failure(_ owner: String = "ines", _ repository: String = "novels", _ branch: String = "main", _ folder: String = "") -> GitHubLocationError? {
    do throws(GitHubLocationError) {
      _ = try Location(owner: owner, repository: repository, branch: branch, folder: folder)
      return nil
    } catch {
      return error
    }
  }

  @Test func shouldKeepOneAddressHoweverTheOwnerRepositoryAndFolderAreWritten() throws {
    let written = [
      try Location(owner: "ines", repository: "novels", branch: "main", folder: "library"),
      try Location(owner: "Ines", repository: "Novels.git", branch: "main", folder: "/library/"),
      try Location(owner: "INES", repository: "NOVELS.GIT", branch: "main", folder: "library/"),
    ]
    #expect(Set(written.map(\.url.text)) == [GitHubFront.address])
    #expect(try Location(owner: "ines", repository: "novels", branch: "Main", folder: "Library").url.text == "https://github.com/ines/novels/tree/Main/Library/")
  }

  @Test func shouldReadTheRepositoryBranchAndFolderBackFromTheAddressItBuilt() throws {
    let cases = [("Ines", "Novels.git", "feature/new-novels", "/a/b/"), ("ines", "novels", "main", ""), ("ines", "novels", "romane-ü", "library")]
    for (owner, repository, branch, folder) in cases {
      let built = try Location(owner: owner, repository: repository, branch: branch, folder: folder)
      let read = try #require(Location(serving: built.url))
      #expect([read.owner, read.repository, read.branch, read.folder] == ["ines", "novels", branch, folder.trimmingCharacters(in: CharacterSet(charactersIn: "/"))])
    }
  }

  @Test func shouldReadEveryFileThroughTheContentsAPIAtTheBranch() throws {
    let cases = [
      ("main", "library", "contents/library/", "main"), ("main", "", "contents/", "main"), ("feature/new-novels", "a/b", "contents/a/b/", "feature%2Fnew-novels"),
      ("release.1.2", "", "contents/", "release.1.2"), ("a%2Fb&ref=x#y+z", "", "contents/", "a%252Fb%26ref%3Dx%23y%2Bz"), ("romane-ü", "", "contents/", "romane-%C3%BC"),
    ]
    for (branch, folder, directory, reference) in cases {
      let location = try Location(owner: "ines", repository: "novels", branch: branch, folder: folder)
      let origin = try CatalogOrigin(location.url)
      let api = "https://api.github.com/repos/ines/novels/" + directory
      #expect(origin.index.absoluteString == api + "index.json?ref=" + reference, "\(branch)")
      let file = origin.resolve(try F.path("novels/3f1c/novel.json"))
      #expect(file.absoluteString == api + "novels/3f1c/novel.json?ref=" + reference, "\(branch)")
      #expect(origin.admits(origin.index) && origin.admits(file), "\(branch)")
      #expect(Location(serving: location.url) == location, "\(branch)")
    }
  }

  @Test func shouldNameThePartThatCannotBeUsed() {
    for owner in ["", "two words", "a/b", "..", "ines.okafor", "ïnes", String(repeating: "a", count: 101)] { #expect(Self.failure(owner) == .invalidOwner, "\(owner)") }
    for repository in ["", ".", "..", ".git", "a/b", "a b", "a?b", "a%2Fb"] { #expect(Self.failure("ines", repository) == .invalidRepository, "\(repository)") }
    let branches = [
      "", "@", "/main", "main/", "a//b", "a..b", "a b", "a~1", "a^", "a:b", "a?", "a*", "a[b", "a\\b", "a@{1}", "main.", ".hidden", "a/.b", "a.lock", "a.lock/b", "a\u{7F}", "a\nb",
      String(repeating: "a", count: 256),
    ]
    for branch in branches { #expect(Self.failure("ines", "novels", branch) == .invalidBranch, "\(branch)") }
    for folder in ["with space", "../other", "a/./b", "a//b", "a%2e", "ä", "a?ref=x"] { #expect(Self.failure("ines", "novels", "main", folder) == .invalidFolder, "\(folder)") }
    #expect(Self.failure("ines_corp", ".github", "dependabot/npm/a@2", "a/b~c") == nil)
  }

  @Test func shouldTellAGitHubCatalogFromItsAddressAlone() throws {
    for address in [
      GitHubFront.address, "https://github.com/Ines/Novels/tree/main/library", "https://GitHub.com/ines/novels.git/tree/main/library/",
      "https://github.com:443/ines/novels/tree/main/library/", "https://github.com/ines/novels/tree/main/library/index.json",
    ] {
      #expect(try CatalogOrigin(F.sourceURL(address)).index.absoluteString == GitHubFront.contents + "index.json?ref=main", "\(address)")
    }
  }

  @Test func shouldLeaveEveryOtherAddressThePlainWebOriginItWas() throws {
    let addresses = [
      "https://github.com/ines/novels/", "https://github.com/ines/novels/raw/main/library/", "https://github.com/ines/novels/blob/main/library/",
      "https://github.com/ines/novels/releases/download/v1/", "https://raw.githubusercontent.com/ines/novels/main/library/", "https://www.github.com/ines/novels/tree/main/",
      "https://github.com:8443/ines/novels/tree/main/", "https://github.com.evil.example/ines/novels/tree/main/", "https://ines.github.io/novels/tree/main/",
      "https://api.github.com/repos/ines/novels/contents/", "https://github.com/ines/novels/tree/main/a%20b/", "https://gitlab.com/ines/novels/tree/main/",
    ]
    for address in addresses {
      let origin = try CatalogOrigin(try F.sourceURL(address))
      #expect(origin.gitHub == nil, "\(address)")
      #expect(origin.headers.isEmpty)
      #expect(origin.index.absoluteString == address + "index.json")
      #expect(origin.admits(origin.index))
    }
    #expect(CatalogContractTests.code { try CatalogOrigin(try F.sourceURL("http://github.com/ines/novels/tree/main/")) } == "catalog.insecure_source")
  }

  @Test func shouldAdmitOnlyTheSameRepositoryFolderAndBranch() throws {
    let origin = try CatalogOrigin(try F.sourceURL(GitHubFront.address))
    let refused = [
      "https://api.github.com/repos/ines/novels/contents/library/index.json", "https://api.github.com/repos/ines/novels/contents/library/index.json?ref=other",
      "https://api.github.com/repos/ines/novels/contents/library/index.json?ref=main&ref=other",
      "https://api.github.com/repos/ines/novels/contents/library/index.json?ref=main&token=x",
      "https://api.github.com/repos/ines/novels/contents/library/index.json?", "https://api.github.com/repos/ines/novels/contents/index.json?ref=main",
      "https://api.github.com/repos/ines/novels/contents/library/../secrets.json?ref=main",
      "https://api.github.com/repos/ines/novels/contents/library/%2e%2e/secrets.json?ref=main",
      "https://api.github.com/repos/ines/other/contents/library/index.json?ref=main", "https://api.github.com/repos/ada/novels/contents/library/index.json?ref=main",
      "https://api.github.com/repositories/42/contents/library/index.json?ref=main", "https://github.com/ines/novels/contents/library/index.json?ref=main",
      "https://raw.githubusercontent.com/repos/ines/novels/contents/library/index.json?ref=main", "https://x@api.github.com/repos/ines/novels/contents/library/index.json?ref=main",
      "http://api.github.com/repos/ines/novels/contents/library/index.json?ref=main", "https://api.github.com:444/repos/ines/novels/contents/library/index.json?ref=main",
    ]
    for address in refused { #expect(!origin.admits(try #require(URL(string: address))), "\(address)") }
    #expect(origin.contains(try #require(URL(string: "https://api.github.com/repositories/42"))))
    #expect(!origin.contains(try #require(URL(string: GitHubFront.address))))
  }

  @Test func shouldReadTheAddressesGitHubShows() {
    let cases: [(String, String?, String?)] = [
      ("https://github.com/Ines/novels", nil, nil), ("github.com/Ines/novels/", nil, nil), (" https://www.github.com/Ines/novels.git\n", nil, nil),
      ("https://github.com/Ines/novels?tab=readme-ov-file#novels", nil, nil), ("https://github.com/Ines/novels/tree/main", "main", ""),
      ("https://github.com/Ines/novels/tree/main/a/b/", "main", "a/b"), ("https://github.com/Ines/novels/blob/main/a/index.json", "main", "a"),
      ("https://github.com/Ines/novels/blob/main/index.json", "main", ""), ("https://github.com/Ines/novels/tree/feature%2Fx/a", "feature/x", "a"),
      ("https://github.com/Ines/novels/tree/feature/x/a", "feature", "x/a"), ("https://github.com/Ines/novels/tree/main/a%20b", "main", "a b"),
    ]
    for (text, branch, folder) in cases {
      let address = GitHubAddress(text)
      #expect(address?.owner == "Ines" && address?.repository == "novels", "\(text)")
      #expect(address?.branch == branch && address?.folder == folder, "\(text)")
    }
    let others = [
      "", "novels", "Ines/novels", "https://github.com", "https://github.com/Ines", "https://gitlab.com/Ines/novels", "https://t0ken@github.com/Ines/novels",
      "https://github.com/Ines/novels/releases/download/v1", "https://github.com/Ines/novels/raw/main/a", "https://github.com/Ines/novels/tree", "ftp://github.com/Ines/novels",
      "git@github.com:Ines/novels.git",
    ]
    for text in others { #expect(GitHubAddress(text) == nil, "\(text)") }
  }
}
