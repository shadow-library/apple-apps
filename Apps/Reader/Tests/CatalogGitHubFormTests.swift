import Foundation
import ReaderCore
import ShadowAppShell
import Testing

@testable import Reader

nonisolated enum GitHubFixture {
  static let address = "https://github.com/ines/novels/tree/main/library/"
  static let contents = "https://api.github.com/repos/ines/novels/contents/library/"

  /// The app's clients share one pacer, which remembers the tokens GitHub refused, so each test takes its own.
  static func token() -> String { "github_pat_\(UUID().uuidString.lowercased())" }

  static func form(token: String = token(), _ change: (inout CatalogGitHubForm) -> Void = { _ in }) -> CatalogGitHubForm {
    var form = CatalogGitHubForm()
    form.owner = "ines"
    form.repository = "novels"
    form.folder = "library"
    form.token = token
    change(&form)
    return form
  }
}

@Suite("CatalogGitHubForm", TestTimeLimit.quick)
struct CatalogGitHubFormTests {
  private static func issue(_ form: CatalogGitHubForm) -> CatalogField? {
    do throws(CatalogFieldIssue) {
      _ = try form.target()
      return nil
    } catch {
      return error.field
    }
  }

  @Test("should give one address however the repository is typed or pasted")
  func shouldGiveOneAddress() throws {
    let forms = [
      GitHubFixture.form(token: "t"), GitHubFixture.form(token: " Bearer t\n") { ($0.owner, $0.repository, $0.folder) = (" Ines ", "Novels.git", "/library/") },
      GitHubFixture.form(token: "t") { ($0.owner, $0.repository) = ("", "Ines/novels") },
      GitHubFixture.form(token: "t") { ($0.owner, $0.repository) = ("", "https://github.com/ines/novels.git") },
      GitHubFixture.form(token: "t") { ($0.owner, $0.repository, $0.branch, $0.folder) = ("", "github.com/Ines/Novels/tree/main/library", "", "") },
      GitHubFixture.form(token: "t") { ($0.owner, $0.repository, $0.branch, $0.folder) = ("https://github.com/ines/novels/blob/main/library/index.json", "", "dev", "other") },
    ]
    for form in forms {
      #expect(form.missing.isEmpty)
      let target = try form.target()
      #expect(target == CatalogTarget(url: try CatalogFixture.url(GitHubFixture.address), credential: .bearer("t")))
    }
  }

  @Test("should take a pasted address apart into the fields, keeping what the address does not say")
  func shouldSpreadAnAddress() throws {
    let root = GitHubFixture.form(token: "t") { ($0.owner, $0.repository, $0.branch) = ("", "https://github.com/Ines/novels?tab=readme-ov-file", "dev") }.spread
    #expect([root.owner, root.repository, root.branch, root.folder, root.token] == ["Ines", "novels", "dev", "library", "t"])
    #expect(root.spread == root)
    let slashed = GitHubFixture.form { $0.repository = "https://github.com/ines/novels/tree/feature/x/library" }.spread
    #expect([slashed.branch, slashed.folder] == ["feature", "x/library"])
    let typed = GitHubFixture.form { $0.branch = "feature/x" }
    #expect(typed.spread == typed)
    #expect(try typed.target().url.text == "https://github.com/ines/novels/tree/feature%2Fx/library/")
  }

  @Test("should name the field that is wrong, and list what is still empty")
  func shouldNameFields() {
    let cases: [(CatalogGitHubForm, CatalogField)] = [
      (GitHubFixture.form { $0.owner = "ines okafor" }, .owner), (GitHubFixture.form { $0.repository = "my novels" }, .repository),
      (GitHubFixture.form { $0.branch = "a..b" }, .branch), (GitHubFixture.form { $0.folder = "with space" }, .folder), (GitHubFixture.form(token: "two words"), .token),
    ]
    for (form, field) in cases {
      #expect(Self.issue(form) == field)
      #expect(form.missing.isEmpty)
    }
    #expect(CatalogGitHubForm().missing == [.owner, .repository, .token])
    #expect(GitHubFixture.form { ($0.branch, $0.token) = (" ", "") }.missing == [.branch, .token])
    #expect(CatalogField.names([.owner, .repository, .branch, .token]).contains("Repository"))
  }

  @Test("should allow a tilde in a repository's folder, which a bucket's folder refuses")
  func shouldAllowATildeOnlyOnGitHub() throws {
    #expect(try GitHubFixture.form { $0.folder = "a~b" }.target().url.text == "https://github.com/ines/novels/tree/main/a~b/")
    #expect(
      throws: CatalogFieldIssue(field: .folder, message: "A folder uses only letters, digits, dots, hyphens and underscores, separated by slashes.")
    ) { try KeyFixture.form { $0.folder = "a~b" }.target() }
    #expect(
      throws: CatalogFieldIssue(field: .folder, message: "A folder uses only letters, digits, dots, hyphens, underscores and tildes (~), separated by slashes.")
    ) { try GitHubFixture.form { $0.folder = "a b" }.target() }
  }

  @Test("should never show the token in a description or a dump")
  func shouldRedactTheToken() throws {
    let form = GitHubFixture.form(token: "s3cret")
    for value in [form, try form.target()] as [Any] {
      var dumped = ""
      dump(value, to: &dumped)
      for text in [String(describing: value), String(reflecting: value), dumped] { #expect(!text.contains("s3cret")) }
    }
  }

  @Test("should send a repository's web page to the GitHub choice and leave other github.com addresses as they were")
  func shouldPointRepositoriesToGitHub() throws {
    for address in ["https://github.com/ines/novels", "github.com/ines/novels.git", "https://github.com/ines/novels/tree/main/library?x=1", "http://github.com/ines/novels"] {
      #expect(CatalogAddress.parse(address) == .failure(.gitHub), "\(address)")
    }
    for address in ["https://raw.githubusercontent.com/ines/novels/main/library/", "https://github.com/ines/novels/releases/download/v1/", "https://ines.github.io/novels/"] {
      #expect(try CatalogAddress.parse(address).get().text == address)
    }
  }
}

@Suite("AddCatalogModel with GitHub", TestTimeLimit.standard)
@MainActor
struct AddGitHubCatalogModelTests {
  private static func harness() throws -> CatalogHarness {
    let harness = try CatalogHarness()
    try harness.site.publish([], name: "Night Shelf")
    harness.site.answer(under: GitHubFixture.contents, query: "?ref=main")
    return harness
  }

  private static func model(_ harness: CatalogHarness, _ form: CatalogGitHubForm) -> AddCatalogModel {
    let model = AddCatalogModel(service: harness.service())
    model.access = .gitHub
    model.gitHub = form
    return model
  }

  private static func test(_ model: AddCatalogModel) async throws {
    model.runTest()
    try await LibraryHarness.eventually { model.passed != nil }
  }

  @Test("should test through GitHub's API, fill the fields from a pasted address, and save the token beside the github.com address")
  func shouldAddARepository() async throws {
    let harness = try Self.harness()
    defer { harness.tearDown() }
    let token = GitHubFixture.token()
    let model = Self.model(harness, GitHubFixture.form(token: token) { ($0.owner, $0.repository, $0.folder) = ("", "https://github.com/Ines/novels/tree/main/library", "") })
    #expect(model.canTest)
    try await Self.test(model)
    #expect([model.gitHub.owner, model.gitHub.repository, model.gitHub.folder] == ["Ines", "novels", "library"])
    #expect(harness.site.requests(to: "index.json") == 1)
    #expect(harness.site.authorizations == ["Bearer \(token)"])

    let added = try #require(await model.add())
    #expect(try await harness.service().sources().map(\.url.text) == [GitHubFixture.address])
    #expect(harness.credentials.stored == [added: .bearer(token)])

    let again = Self.model(harness, GitHubFixture.form(token: GitHubFixture.token()) { $0.owner = "INES" })
    try await Self.test(again)
    #expect(await again.add() == nil)
    #expect(again.addFailure?.detail == "library.duplicate_source")
    #expect(harness.credentials.stored == [added: .bearer(token)])
  }

  @Test("should not test without a token, and name a wrong field without sending anything")
  func shouldNeedATokenAndGoodFields() throws {
    let harness = try Self.harness()
    defer { harness.tearDown() }
    let model = Self.model(harness, GitHubFixture.form(token: ""))
    #expect(!model.canTest)
    #expect(model.missing == [.token])
    model.gitHub.token = "two words"
    model.runTest()
    #expect(model.issue?.field == .token)
    #expect(model.test == .idle)
    model.gitHub.token = GitHubFixture.token()
    #expect(model.issue == nil)
    model.gitHub.branch = "a b"
    model.runTest()
    #expect(model.issue?.field == .branch)
    #expect(harness.site.authorizations.isEmpty)
  }

  @Test("should need a new test after any edit, and drop the token with the access or the sheet")
  func shouldResetAndForget() async throws {
    let harness = try Self.harness()
    defer { harness.tearDown() }
    let edits: [(inout CatalogGitHubForm) -> Void] = [
      { $0.owner = "ada" }, { $0.repository = "other" }, { $0.branch = "dev" }, { $0.folder = "" }, { $0.token = "another" },
    ]
    for edit in edits {
      let model = Self.model(harness, GitHubFixture.form())
      try await Self.test(model)
      edit(&model.gitHub)
      #expect(model.test == .idle)
      #expect(await model.add() == nil)
    }
    let model = Self.model(harness, GitHubFixture.form())
    try await Self.test(model)
    model.access = .web
    #expect(model.test == .idle)
    #expect(model.gitHub.token.isEmpty)
    #expect(model.gitHub.repository == "novels")
    model.access = .gitHub
    model.gitHub.token = GitHubFixture.token()
    model.forgetSecrets()
    #expect(model.gitHub.token.isEmpty)
    #expect(harness.credentials.stored.isEmpty)
  }

  @Test("should say what GitHub refused", arguments: [(401, "catalog.token_rejected"), (403, "catalog.repository_refused"), (404, "catalog.repository_not_found")])
  func shouldShowGitHubsRefusals(status: Int, code: String) async throws {
    let harness = try Self.harness()
    defer { harness.tearDown() }
    harness.site.fail("index.json", status: status)
    let model = Self.model(harness, GitHubFixture.form())
    model.runTest()
    try await LibraryHarness.eventually { if case .failed = model.test { true } else { false } }
    guard case .failed(let failure) = model.test else { return }
    #expect(failure.detail == code)
    #expect(failure.headline.contains("GitHub"))
    #expect(!model.canAdd)
  }
}

@Suite("SourcesModel with GitHub", TestTimeLimit.standard)
@MainActor
struct GitHubSourcesModelTests {
  @Test("should ask a synced GitHub catalog for a token and nothing else, whatever is saved for it")
  func shouldAskOnlyForAToken() throws {
    for state in [CredentialState.absent, .token, .keys(region: "auto"), .elsewhere, .damaged, .unavailable] {
      let access = SourceAccess(url: try CatalogFixture.url(GitHubFixture.address), state: state)
      #expect(access.isGitHub)
      #expect(!access.offersKinds)
      var form = SourceAccessForm()
      form.choose(.keys)
      #expect(form.kind(for: access) == .token)
      #expect(!form.isComplete(for: access))
      form.token = "t"
      #expect(try form.credential(for: access) == .bearer("t"))
    }
    #expect(!SourceAccess(url: try CatalogFixture.url("https://github.com/ines/novels/releases/download/v1/"), state: .absent).isGitHub)
  }

  @Test("should say a token is missing without sending anything, and refresh once one is saved")
  func shouldLeadToAToken() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    try harness.site.publish([])
    harness.site.answer(under: GitHubFixture.contents, query: "?ref=main")
    let source = try await harness.addSource(at: GitHubFixture.address)
    let model = SourcesModel(service: harness.service())
    await model.refresh(try await harness.summary(source))
    #expect(model.refreshFailures[source]?.detail == "catalog.token_missing")
    #expect(harness.site.authorizations.isEmpty)

    let token = GitHubFixture.token()
    #expect(model.save(.bearer(token), for: try await harness.summary(source)))
    #expect(model.refreshFailures[source] == nil)
    await model.refresh(try await harness.summary(source))
    #expect(model.refreshFailures[source] == nil)
    #expect(model.facts[source] != nil)
    #expect(harness.site.authorizations.allSatisfy { $0 == "Bearer \(token)" })
  }
}
