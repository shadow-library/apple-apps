import Foundation
import ReaderCore
import ShadowAppShell
import Testing

@testable import Reader

@Suite("CatalogAddress", TestTimeLimit.quick)
struct CatalogAddressTests {
  @Test(
    "should accept an https or loopback address in one canonical form",
    arguments: [
      ("https://catalog.example.org/library/", "https://catalog.example.org/library/"),
      ("https://catalog.example.org/library", "https://catalog.example.org/library/"),
      ("  HTTPS://Catalog.Example.ORG/library/index.json  ", "https://catalog.example.org/library/"),
      ("catalog.example.org", "https://catalog.example.org/"),
      ("catalog.example.org/novels", "https://catalog.example.org/novels/"),
      ("http://localhost:8080/", "http://localhost:8080/"),
      ("http://127.0.0.1:8080/catalog", "http://127.0.0.1:8080/catalog/"),
      ("http://[::1]:8080/", "http://[::1]:8080/"),
      ("https://catalog.example.org:8443/a/b", "https://catalog.example.org:8443/a/b/"),
      ("https://catalog.example.org:443/a", "https://catalog.example.org/a/"),
      ("http://localhost:80/", "http://localhost/"),
      ("https://Bücher.example/", "https://xn--bcher-kva.example/"),
    ])
  func shouldAcceptAddress(typed: String, stored: String) throws {
    let url = try CatalogAddress.parse(typed).get()
    #expect(url.text == stored)
  }

  @Test(
    "should refuse an address a catalog cannot be read from, saying why",
    arguments: [
      ("", CatalogAddressProblem.empty),
      ("   ", .empty),
      ("http://catalog.example.org/", .insecure),
      ("http://192.168.1.10/", .insecure),
      ("ftp://catalog.example.org/", .unsupportedScheme),
      ("file:///Users/me/catalog", .unsupportedScheme),
      ("https://user:secret@catalog.example.org/", .credentials),
      ("https://token@catalog.example.org/", .credentials),
      ("https://catalog.example.org/?token=abc", .query),
      ("https://catalog.example.org/?", .query),
      ("https://catalog.example.org/#top", .fragment),
      ("/library/index.json", .noHost),
      ("https:///library", .noHost),
      ("catalog example.org", .malformed),
    ])
  func shouldRefuseAddress(typed: String, problem: CatalogAddressProblem) {
    #expect(CatalogAddress.parse(typed) == .failure(problem))
  }

  @Test("should show a look-alike host as its punycode, so it can't pass for the real one")
  func shouldExposeHomographs() throws {
    let lookalike = try CatalogAddress.parse("https://p\u{0430}ypal.com/catalog").get()
    #expect(lookalike.text == "https://xn--pypal-4ve.com/catalog/")
    #expect(CatalogAddress.host(of: lookalike) == "xn--pypal-4ve.com")
    #expect(CatalogAddress.display(lookalike) == "https://xn--pypal-4ve.com/catalog/")
    #expect(CatalogAddress.parse("https://paypal.com/catalog") != .success(lookalike))
  }

  @Test("should have a message for every problem")
  func shouldDescribeEveryProblem() {
    let problems: [CatalogAddressProblem] = [.empty, .malformed, .unsupportedScheme, .noHost, .insecure, .credentials, .gitHub, .query, .fragment]
    #expect(Set(problems.map(CatalogAddress.message)).count == problems.count)
  }

  @Test("should read a token, dropping a pasted Bearer prefix and refusing what a header cannot carry")
  func shouldReadTokens() {
    #expect(CatalogTokenInput("") == .none)
    #expect(CatalogTokenInput("   ") == .none)
    #expect(CatalogTokenInput(" abc.DEF-123_~+/= ") == .valid("abc.DEF-123_~+/="))
    #expect(CatalogTokenInput("Bearer abc123") == .valid("abc123"))
    #expect(CatalogTokenInput("bearer   abc123") == .valid("abc123"))
    #expect(CatalogTokenInput("two words") == .invalid)
    #expect(CatalogTokenInput("=leading") == .invalid)
    #expect(CatalogTokenInput("tök") == .invalid)
  }
}

@Suite("AddCatalogModel", TestTimeLimit.standard)
@MainActor
struct AddCatalogModelTests {
  private static let secret = "s3cret-token.ABC"

  @Test("should test only the index with the typed token and store nothing until Add")
  func shouldTestBeforeStoring() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    try harness.site.publish([SiteNovel(id: "glass-stair", title: "The Glass Stair")], name: "Night Shelf", contact: "night@example.org")
    let model = AddCatalogModel(service: harness.service())
    model.address = "catalog.example.org/library"
    model.token = "Bearer \(Self.secret)"
    #expect(!model.canAdd)

    model.runTest()
    try await LibraryHarness.eventually { model.passed != nil }

    #expect(model.passed == CatalogProbe(url: try CatalogFixture.url(), name: "Night Shelf", contact: "night@example.org", count: 1))
    #expect(harness.site.authorizations == ["Bearer \(Self.secret)"])
    #expect(harness.site.requests(to: "index.json") == 1)
    #expect(try await harness.service().sources().isEmpty)
    #expect(harness.credentials.stored.isEmpty)
    #expect(model.resolvedName == "Night Shelf")
    #expect(model.canAdd)

    let added = try #require(await model.add())
    let sources = try await harness.service().sources()
    #expect(sources.map(\.id) == [added])
    #expect(sources.first?.name == "Night Shelf")
    #expect(sources.first?.url.text == CatalogSite.base)
    #expect(harness.credentials.stored == [added: .bearer(Self.secret)])
    #expect(harness.credentials.addresses == [added: try CatalogFixture.url()])
  }

  @Test("should forget a passing test when the address or token changes")
  func shouldInvalidateTheTest() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    try harness.site.publish([])
    let model = AddCatalogModel(service: harness.service())
    model.address = CatalogSite.base
    model.runTest()
    try await LibraryHarness.eventually { model.passed != nil }

    model.token = "another"
    #expect(model.test == .idle)
    #expect(!model.canAdd)
    model.runTest()
    try await LibraryHarness.eventually { model.passed != nil }
    model.address = "https://catalog.example.org/other/"
    #expect(model.test == .idle)
    #expect(!model.canAdd)
  }

  @Test("should drop a test that answers after the address or token changed, and add only with the token that passed")
  func shouldDropStaleTests() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    try harness.site.publish([])
    harness.site.hold("index.json")
    let model = AddCatalogModel(service: harness.service())
    model.address = CatalogSite.base
    model.token = "first-token"
    model.runTest()
    try await LibraryHarness.eventually { harness.site.requests(to: "index.json") == 1 }

    model.token = "second-token"
    #expect(model.test == .idle)
    harness.site.release("index.json")
    try await Task.sleep(for: .milliseconds(50))
    #expect(model.test == .idle)
    #expect(await model.add() == nil)

    model.runTest()
    try await LibraryHarness.eventually { model.passed != nil }
    model.address = "https://catalog.example.org/other/"
    #expect(await model.add() == nil)
    model.address = CatalogSite.base
    model.runTest()
    try await LibraryHarness.eventually { model.passed != nil }
    let added = try #require(await model.add())
    #expect(harness.credentials.stored == [added: .bearer("second-token")])
    #expect(try await harness.service().sources().map(\.url.text) == [CatalogSite.base])
  }

  @Test("should show a refused test by its code and keep Add off")
  func shouldShowTypedFailures() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    harness.site.fail("index.json", status: 401)
    let model = AddCatalogModel(service: harness.service())
    model.address = CatalogSite.base
    model.runTest()
    try await LibraryHarness.eventually { if case .failed = model.test { true } else { false } }
    guard case .failed(let failure) = model.test else { return }
    #expect(failure.detail == "catalog.unauthorized")
    #expect(!model.canAdd)
  }

  @Test("should not test an address or token that cannot be used")
  func shouldRefuseBadInput() throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    let model = AddCatalogModel(service: harness.service())
    model.address = "http://catalog.example.org/"
    #expect(model.addressProblem == .insecure)
    #expect(!model.canTest)
    model.address = CatalogSite.base
    model.token = "not a token"
    #expect(model.tokenInput == .invalid)
    #expect(!model.canTest)
    model.address = ""
    #expect(model.addressProblem == nil)
  }

  @Test("should remove the source again when the keychain refuses its token")
  func shouldRollBackWithoutAToken() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    try harness.site.publish([])
    harness.credentials.failsSaving = true
    let model = AddCatalogModel(service: harness.service())
    model.address = CatalogSite.base
    model.token = Self.secret
    model.runTest()
    try await LibraryHarness.eventually { model.passed != nil }

    #expect(await model.add() == nil)
    #expect(model.addFailure?.detail == "catalog.invalid_token")
    #expect(try await harness.service().sources().isEmpty)
    #expect(harness.credentials.stored.isEmpty)
  }

  @Test("should refuse a catalog already in the library")
  func shouldRefuseDuplicates() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    try harness.site.publish([])
    _ = try await harness.addSource()
    let model = AddCatalogModel(service: harness.service())
    model.address = "https://CATALOG.example.org/library/index.json"
    model.runTest()
    try await LibraryHarness.eventually { model.passed != nil }

    #expect(await model.add() == nil)
    #expect(model.addFailure?.detail == "library.duplicate_source")
    #expect(try await harness.service().sources().count == 1)
  }

  @Test("should never show the token in a description, a dump or the probe's credentials")
  func shouldRedactTheToken() throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    let model = AddCatalogModel(service: harness.service())
    model.address = "https://user:\(Self.secret)@catalog.example.org/"
    model.token = Self.secret
    var dumped = ""
    dump(model, to: &dumped)
    let probe = ProbeCredentials(CatalogTarget(url: try CatalogFixture.url(), credential: .bearer(Self.secret)))
    var dumpedInput = ""
    dump(model.tokenInput, to: &dumpedInput)
    let texts = [
      String(describing: model), String(reflecting: model), dumped, String(describing: model.tokenInput), String(reflecting: model.tokenInput), dumpedInput,
      String(describing: probe), String(reflecting: probe),
    ]
    for text in texts { #expect(!text.contains(Self.secret), "\(text)") }
  }
}
