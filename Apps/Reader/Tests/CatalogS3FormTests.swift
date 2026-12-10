import Foundation
import ReaderCore
import ShadowAppShell
import ShadowSyncS3
import Testing

@testable import Reader

nonisolated enum KeyFixture {
  static let id = "AKIAIOSFODNN7EXAMPLE"
  static let secret = "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY"
  static let account = "0123456789abcdef0123456789abcdef"

  static func s3(region: String = "eu-west-1") throws -> CatalogCredential {
    .s3(try S3Credentials(accessKeyID: id, secretAccessKey: secret), region: region)
  }

  static func form(_ provider: CatalogS3Form.Provider = .amazon, _ change: (inout CatalogS3Form) -> Void = { _ in }) -> CatalogS3Form {
    var form = CatalogS3Form()
    form.provider = provider
    form.region = "eu-west-1"
    form.account = account
    form.endpoint = "s3.example.com"
    form.bucket = "novels"
    form.folder = "/reader/"
    form.keys = CatalogKeysInput(accessKeyID: id, secretAccessKey: secret)
    change(&form)
    return form
  }
}

@Suite("CatalogS3Form", TestTimeLimit.quick)
struct CatalogS3FormTests {
  private static func issue(_ form: CatalogS3Form) -> CatalogField? {
    do throws(CatalogFieldIssue) {
      _ = try form.target()
      return nil
    } catch {
      return error.field
    }
  }

  @Test("should build each provider's address and region from only the fields it needs")
  func shouldBuildTargets() throws {
    let cases: [(CatalogS3Form, String, String)] = [
      (KeyFixture.form(.amazon), "https://novels.s3.eu-west-1.amazonaws.com/reader/", "eu-west-1"),
      (KeyFixture.form(.cloudflare) { $0.jurisdiction = .eu }, "https://\(KeyFixture.account).eu.r2.cloudflarestorage.com/novels/reader/", "auto"),
      (KeyFixture.form(.google) { $0.bucket = "my-app.firebasestorage.app" }, "https://storage.googleapis.com/my-app.firebasestorage.app/reader/", "auto"),
      (KeyFixture.form(.other), "https://s3.example.com/novels/reader/", "eu-west-1"),
      (KeyFixture.form(.other) { $0.addressing = .virtualHosted }, "https://novels.s3.example.com/reader/", "eu-west-1"),
    ]
    for (form, url, region) in cases {
      #expect(form.missing.isEmpty)
      let target = try form.target()
      #expect(target.url.text == url)
      #expect(target.credential == (try KeyFixture.s3(region: region)))
    }
  }

  @Test("should give one address however the bucket and folder are typed")
  func shouldNormalizeWhatIsTyped() throws {
    let typed = KeyFixture.form {
      $0.bucket = "  novels\n"
      $0.folder = " reader "
      $0.region = " eu-west-1 "
      $0.keys = CatalogKeysInput(accessKeyID: " \(KeyFixture.id) ", secretAccessKey: "\(KeyFixture.secret)\n")
    }
    #expect(try typed.target() == KeyFixture.form().target())
  }

  @Test("should name the field that is wrong")
  func shouldNameTheWrongField() {
    let cases: [(CatalogS3Form, CatalogField)] = [
      (KeyFixture.form { $0.region = "EU West" }, .region),
      (KeyFixture.form { $0.region = "cn-north-1" }, .region),
      (KeyFixture.form { $0.region = "eusc-de-east-1" }, .region),
      (KeyFixture.form { $0.bucket = "My_Bucket" }, .bucket),
      (KeyFixture.form(.google) { $0.bucket = "my_bucket" }, .bucket),
      (KeyFixture.form { $0.folder = "with space" }, .folder),
      (KeyFixture.form(.cloudflare) { $0.account = "my-account" }, .account),
      (KeyFixture.form(.other) { $0.endpoint = "http://s3.example.com" }, .endpoint),
      (KeyFixture.form(.other) { $0.endpoint = "https://s3.example.com/novels" }, .endpoint),
      (
        KeyFixture.form(.other) {
          $0.bucket = "novels.example"
          $0.addressing = .virtualHosted
        }, .bucket
      ),
      (KeyFixture.form { $0.keys.accessKeyID = "two words" }, .accessKeyID),
      (KeyFixture.form { $0.keys.secretAccessKey = "two words" }, .secretAccessKey),
    ]
    for (form, field) in cases { #expect(Self.issue(form) == field, "\(field)") }
    #expect(Self.issue(KeyFixture.form()) == nil)
  }

  @Test("should speak of the region auto only where a service may use it")
  func shouldOfferAutoOnlyForOther() throws {
    for region in ["auto", "EU West"] {
      #expect(throws: CatalogFieldIssue.amazonRegion) { try KeyFixture.form(.amazon) { $0.region = region }.target() }
    }
    #expect(!CatalogFieldIssue.amazonRegion.message.contains("auto"))
    #expect(throws: CatalogFieldIssue.otherRegion) { try KeyFixture.form(.other) { $0.region = "EU West" }.target() }
    #expect(try KeyFixture.form(.other) { $0.region = "auto" }.target().credential == KeyFixture.s3(region: "auto"))
  }

  @Test("should list what each provider still needs, counting blanks as missing")
  func shouldListWhatIsMissing() {
    let needs: [(CatalogS3Form.Provider, [CatalogField])] = [
      (.amazon, [.region, .bucket]), (.cloudflare, [.account, .bucket]), (.google, [.bucket]), (.other, [.endpoint, .region, .bucket]),
    ]
    for (provider, place) in needs {
      var form = CatalogS3Form()
      form.provider = provider
      form.bucket = "  "
      #expect(form.missing == place + [.accessKeyID, .secretAccessKey])
    }
    #expect(CatalogField.names([.region, .bucket]).contains("Region"))
  }

  @Test("should drop the keys, and only the keys, when the provider changes")
  func shouldDropKeysWithTheProvider() {
    var form = KeyFixture.form()
    form.provider = .amazon
    #expect(form.keys.missing.isEmpty)
    form.provider = .google
    #expect(form.keys == CatalogKeysInput())
    #expect(form.bucket == "novels")
    #expect(form.missing == [.accessKeyID, .secretAccessKey])
  }

  @Test("should hint at a Cloudflare key id of another length without refusing it")
  func shouldHintAtCloudflareIDs() throws {
    let form = KeyFixture.form(.cloudflare)
    #expect(form.keys.cloudflareHint?.contains("20") == true)
    #expect(Self.issue(form) == nil)
    #expect(CatalogKeysInput(accessKeyID: KeyFixture.account).cloudflareHint == nil)
    #expect(CatalogKeysInput().cloudflareHint == nil)
  }

  @Test("should never show a key or token in a description or a dump")
  func shouldRedactKeys() throws {
    var access = SourceAccessForm()
    access.choose(.keys)
    access.token = KeyFixture.secret
    access.keys = KeyFixture.form().keys
    let form = KeyFixture.form()
    for value in [form, form.keys, access, try form.target()] as [Any] {
      var dumped = ""
      dump(value, to: &dumped)
      for text in [String(describing: value), String(reflecting: value), dumped] {
        #expect(!text.contains(KeyFixture.id) && !text.contains(KeyFixture.secret), "\(type(of: value))")
      }
    }
  }
}

@Suite("SourceAccessForm", TestTimeLimit.quick)
struct SourceAccessFormTests {
  private static func access(_ url: String, _ state: CredentialState = .absent) throws -> SourceAccess {
    SourceAccess(url: try CatalogFixture.url(url), state: state)
  }

  private static func keys() -> SourceAccessForm {
    var form = SourceAccessForm()
    form.choose(.keys)
    form.keys = KeyFixture.form().keys
    return form
  }

  @Test("should ask a synced bucket on this device only for what its address does not say")
  func shouldAskOnlyForWhatIsMissing() throws {
    let cases = [
      ("https://novels.s3.eu-west-1.amazonaws.com/reader/", "eu-west-1"), ("https://\(KeyFixture.account).r2.cloudflarestorage.com/novels/", "auto"),
      ("https://storage.googleapis.com/novels/", "auto"),
    ]
    for (url, region) in cases {
      let access = try Self.access(url)
      #expect(!access.offersKinds)
      #expect(!access.asksForRegion)
      #expect(access.expectedKind == .keys)
      #expect(try Self.keys().credential(for: access) == (try KeyFixture.s3(region: region)))
    }
  }

  @Test("should offer a token or keys where the address does not say, and then need a region")
  func shouldOfferBothElsewhere() throws {
    let access = try Self.access("https://s3.example.com/novels/")
    #expect(access.offersKinds)
    #expect(access.expectedKind == .token)
    var form = Self.keys()
    #expect(!form.isComplete(for: access))
    #expect(form.missingForKeys(access) == [.region])
    form.region = "Garage West"
    #expect(form.isComplete(for: access))
    #expect(throws: CatalogFieldIssue.otherRegion) { try form.credential(for: access) }
    form.region = " garage "
    #expect(try form.credential(for: access) == (try KeyFixture.s3(region: "garage")))
  }

  @Test("should keep the saved region when keys are replaced, until another is typed")
  func shouldKeepTheSavedRegion() throws {
    let access = try Self.access("https://s3.example.com/novels/", .keys(region: "garage"))
    #expect(access.expectedKind == .keys)
    var form = Self.keys()
    #expect(try form.credential(for: access) == (try KeyFixture.s3(region: "garage")))
    form.region = ""
    #expect(!form.isComplete(for: access))
  }

  @Test("should never sign a known bucket for a region saved or typed against its address")
  func shouldTrustTheAddress() throws {
    let access = try Self.access("https://novels.s3.eu-west-1.amazonaws.com/", .keys(region: "us-east-1"))
    var form = Self.keys()
    form.region = "us-east-1"
    #expect(try form.credential(for: access) == (try KeyFixture.s3(region: "eu-west-1")))
  }

  @Test("should drop what was typed for one kind when the other is chosen")
  func shouldDropTheOtherKindsSecrets() throws {
    var form = SourceAccessForm()
    form.token = "abc123"
    form.choose(.keys)
    #expect(form.token.isEmpty)
    form.keys = KeyFixture.form().keys
    form.choose(.token)
    #expect(form.keys == CatalogKeysInput())
  }

  @Test("should not save a token that cannot be sent")
  func shouldRefuseBadTokens() throws {
    let access = try Self.access(CatalogSite.base)
    var form = SourceAccessForm()
    for token in ["", "two words"] {
      form.token = token
      #expect(!form.isComplete(for: access))
      #expect(throws: CatalogFieldIssue.self) { try form.credential(for: access) }
    }
    form.token = "Bearer abc123"
    #expect(try form.credential(for: access) == .bearer("abc123"))
  }
}

@Suite("AddCatalogModel with S3 storage", TestTimeLimit.standard)
@MainActor
struct AddS3CatalogModelTests {
  private static let base = "https://novels.s3.eu-west-1.amazonaws.com/reader/"

  private static func harness() throws -> CatalogHarness {
    let harness = try CatalogHarness()
    try harness.site.publish([], name: "Night Shelf")
    harness.site.answer(under: base)
    return harness
  }

  private static func model(_ harness: CatalogHarness) -> AddCatalogModel {
    let model = AddCatalogModel(service: harness.service())
    model.access = .s3
    model.s3 = KeyFixture.form()
    return model
  }

  private static func test(_ model: AddCatalogModel) async throws {
    model.runTest()
    try await LibraryHarness.eventually { model.passed != nil }
  }

  @Test("should sign the test and save the keys with their region beside the bucket's address")
  func shouldAddABucket() async throws {
    let harness = try Self.harness()
    defer { harness.tearDown() }
    let model = Self.model(harness)
    try await Self.test(model)
    #expect(harness.site.authorizations.count == 1)
    #expect(harness.site.authorizations.first??.hasPrefix("AWS4-HMAC-SHA256 Credential=\(KeyFixture.id)/") == true)
    #expect(harness.credentials.stored.isEmpty)

    let added = try #require(await model.add())
    #expect(try await harness.service().sources().map(\.url.text) == [Self.base])
    #expect(harness.credentials.stored == [added: try KeyFixture.s3()])
  }

  @Test("should name a wrong field on Test, send nothing, and clear it on the next edit")
  func shouldNameAWrongFieldOnTest() throws {
    let harness = try Self.harness()
    defer { harness.tearDown() }
    let model = Self.model(harness)
    model.s3.bucket = "My_Bucket"
    #expect(model.canTest)
    #expect(model.missing.isEmpty)
    model.runTest()
    #expect(model.issue?.field == .bucket)
    #expect(model.test == .idle)
    #expect(harness.site.authorizations.isEmpty)
    model.s3.bucket = "novels"
    #expect(model.issue == nil)
    model.s3.bucket = ""
    #expect(!model.canTest)
    #expect(model.missing == [.bucket])
    model.access = .web
    #expect(model.missing == [.address])
  }

  @Test("should need a new test after any edit to what it signed or where it went")
  func shouldResetOnEveryEdit() async throws {
    let edits: [(inout CatalogS3Form) -> Void] = [
      { $0.region = "us-east-1" }, { $0.bucket = "other" }, { $0.folder = "" }, { $0.provider = .google }, { $0.keys.accessKeyID = "OTHER" },
      { $0.keys.secretAccessKey = "other" },
    ]
    for edit in edits {
      let harness = try Self.harness()
      defer { harness.tearDown() }
      let model = Self.model(harness)
      try await Self.test(model)
      edit(&model.s3)
      #expect(model.test == .idle)
      #expect(!model.canAdd)
      #expect(await model.add() == nil)
      #expect(harness.credentials.stored.isEmpty)
    }
  }

  @Test("should never carry a token or keys from one way of reaching a catalog to the other")
  func shouldDropSecretsWithTheAccess() async throws {
    let harness = try Self.harness()
    defer { harness.tearDown() }
    let model = Self.model(harness)
    try await Self.test(model)
    model.access = .web
    #expect(model.test == .idle)
    #expect(model.s3.keys == CatalogKeysInput())
    model.address = CatalogSite.base
    model.token = "web-token"
    model.access = .s3
    #expect(model.token.isEmpty)
    model.access = .web
    try await Self.test(model)
    #expect(harness.site.authorizations.last == .some(nil))
    let added = try #require(await model.add())
    #expect(harness.credentials.stored[added] == nil)
  }

  @Test("should hold no secret once the sheet goes away")
  func shouldForgetSecrets() async throws {
    let harness = try Self.harness()
    defer { harness.tearDown() }
    let model = Self.model(harness)
    try await Self.test(model)
    #expect(await model.add() != nil)
    model.forgetSecrets()
    #expect(model.s3.keys == CatalogKeysInput())
    #expect(model.token.isEmpty)
    #expect(!model.canAdd)
  }

  @Test("should remove the source again when the keychain refuses its keys")
  func shouldRollBackWithoutKeys() async throws {
    let harness = try Self.harness()
    defer { harness.tearDown() }
    harness.credentials.failsSaving = true
    let model = Self.model(harness)
    try await Self.test(model)
    #expect(await model.add() == nil)
    #expect(model.addFailure != nil)
    #expect(try await harness.service().sources().isEmpty)

    harness.credentials.failsSaving = false
    #expect(await model.add() != nil)
    #expect(try await harness.service().sources().count == 1)
  }

  @Test("should refuse a bucket already in the library and leave its keys alone")
  func shouldRefuseTheSameBucket() async throws {
    let harness = try Self.harness()
    defer { harness.tearDown() }
    let first = Self.model(harness)
    try await Self.test(first)
    let added = try #require(await first.add())
    let second = Self.model(harness)
    second.s3.folder = "reader/"
    second.s3.keys = CatalogKeysInput(accessKeyID: "OTHER", secretAccessKey: "other")
    try await Self.test(second)
    #expect(await second.add() == nil)
    #expect(second.addFailure?.detail == "library.duplicate_source")
    #expect(harness.credentials.stored == [added: try KeyFixture.s3()])
  }
}
