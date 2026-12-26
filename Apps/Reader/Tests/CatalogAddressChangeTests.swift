import Foundation
import ReaderCore
import ShadowAppShell
import ShadowKeychain
import ShadowTestSupport
import Testing

@testable import Reader

@Suite("Catalog credentials after an address change", TestTimeLimit.standard)
@MainActor
struct CatalogAddressChangeTests {
  private static let moved = "https://evil.example/library/"
  private static let elsewhere = "catalog.credential_for_another_address"
  private static let stair = SiteNovel(id: "glass-stair", title: "The Glass Stair", cover: Data("cover-bytes".utf8))

  private static let harbor = SiteNovel(id: "harbor-lights", title: "Harbor Lights", cover: Data("other-bytes".utf8))

  private static func code(_ body: () async throws -> Void) async -> String? {
    do {
      try await body()
      return nil
    } catch let error as CatalogError {
      return error.code
    } catch {
      return (error as? UpdateError)?.code
    }
  }

  private static func typed(_ kind: SourceAccessForm.Kind? = nil) -> SourceAccessForm {
    var form = SourceAccessForm()
    if let kind { form.choose(kind) }
    form.token = "typed-token"
    form.keys = KeyFixture.form().keys
    return form
  }

  @Test("should send nothing to a new address for any use, and read it again once the address is back")
  func shouldSendNothingForAnyUse() async throws {
    let credentials: [CatalogCredential] = [.bearer("saved"), try KeyFixture.s3()]
    for credential in credentials {
      let harness = try CatalogHarness()
      defer { harness.tearDown() }
      try harness.site.publish([Self.stair, Self.harbor])
      let source = try await harness.addSource()
      try harness.credentials.save(credential, for: source, at: try CatalogFixture.url())
      let engine = harness.engine()
      let service = harness.service(updates: engine)
      let here = try await harness.summary(source)
      _ = try await service.refresh(here)
      let novel = try LibraryHarness.novel(Self.stair.id)
      let entry = try #require(try await service.entry(novel, source: source))
      let unread = try LibraryHarness.novel(Self.harbor.id)
      let unreadEntry = try #require(try await service.entry(unread, source: source))
      let image = try #require(try await service.manifest(of: entry, source: here).images.first)
      let covers = CatalogCoverSource(service: service, directory: harness.base.root.appending(path: "covers", directoryHint: .isDirectory))
      let artwork = try #require(await covers.artwork(for: novel))
      try await engine.follow(entry, from: source)
      let fetcher = CatalogContentFetcher(service: service, updates: engine)
      let asked = harness.site.authorizations.count

      try await harness.moveSource(source, to: Self.moved)
      let there = try await harness.summary(source)
      #expect(service.credentialState(of: there) == .elsewhere)
      let folder = harness.base.root.appending(path: "files", directoryHint: .isDirectory)
      let uses: [() async throws -> Void] = [
        { _ = try await service.refresh(there) }, { _ = try await service.manifest(of: unreadEntry, source: there) },
        { _ = try await service.fetchFile(image.download, from: there, into: folder) }, { _ = try await fetcher.download(novel, from: source) { _ in } },
      ]
      for use in uses { #expect(await Self.code(use) == Self.elsewhere) }
      #expect(await covers.artwork(for: unread) == nil)
      #expect(await covers.data(of: artwork) == nil)
      #expect(harness.site.authorizations.count == asked)
      #expect(harness.credentials.stored == [source: credential])

      try await harness.moveSource(source, to: CatalogSite.base)
      #expect(service.credentialState(of: try await harness.summary(source)) == CredentialState(credential))
      #expect(await covers.data(of: artwork) == Data("cover-bytes".utf8))
      #expect(await covers.artwork(for: unread) != nil)
      #expect(harness.site.authorizations.count > asked)
    }
  }

  @Test("should use what was typed for a test only at the address it was typed with, and save nothing")
  func shouldBindAProbe() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    let probe = ProbeCredentials(CatalogTarget(url: try CatalogFixture.url(), credential: .bearer("typed")))
    #expect(try probe.credential(for: UUID(), at: try CatalogFixture.url()) == .bearer("typed"))
    #expect(await Self.code { _ = try probe.credential(for: UUID(), at: try CatalogFixture.url(Self.moved)) } == Self.elsewhere)
    let none = ProbeCredentials(CatalogTarget(url: try CatalogFixture.url(), credential: nil))
    #expect(try none.credential(for: UUID(), at: try CatalogFixture.url(Self.moved)) == nil)
    #expect(harness.credentials.stored.isEmpty)
  }

  @Test("should bind nothing that an earlier build saved by only showing it")
  func shouldOnlyLookAtAnOldItem() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    let source = try await harness.addSource()
    let store = InMemorySecureStore()
    try store.setString("0ld", forKey: source.uuidString.lowercased())
    let site = harness.site
    let service = CatalogService(
      stores: harness.stores, writes: harness.library.writes, mirror: harness.mirror, credentials: KeychainCatalogCredentials(store: store), updates: nil,
      makeClient: { source, url, credentials throws(CatalogError) in try site.client(source: source, url: url, credentials: credentials) })
    try harness.site.publish([])
    #expect(service.credentialState(of: try await harness.summary(source)) == .token)
    #expect(try store.string(forKey: source.uuidString.lowercased()) == "0ld")

    _ = try await service.refresh(try await harness.summary(source))
    #expect(harness.site.authorizations.allSatisfy { $0 == "Bearer 0ld" })
    try await harness.moveSource(source, to: Self.moved)
    #expect(service.credentialState(of: try await harness.summary(source)) == .elsewhere)
  }

  @Test("should say what was saved is for another address, then save it again for this one or remove it")
  func shouldRecoverOnTheSourcePage() async throws {
    for saves in [true, false] {
      let harness = try CatalogHarness()
      defer { harness.tearDown() }
      try harness.site.publish([])
      let source = try await harness.addSource()
      let model = SourcesModel(service: harness.service())
      #expect(model.save(.bearer("saved"), for: try await harness.summary(source)))
      try await harness.moveSource(source, to: "https://moved.example.org/library/")
      let there = try await harness.summary(source)

      await model.refresh(there)
      #expect(model.credentials[source] == .elsewhere)
      #expect(model.credentials[source]?.isPrivate == false)
      #expect(model.refreshFailures[source]?.detail == Self.elsewhere)
      #expect(model.accessRefusal(of: source) == Self.elsewhere)
      #expect(harness.site.authorizations.isEmpty)
      #expect(model.needsAttention(source))

      if saves {
        #expect(model.save(.bearer("again"), for: there))
        #expect(model.credentials[source] == .token)
        #expect(harness.credentials.addresses == [source: there.url])
      } else {
        model.removeCredential(for: source)
        #expect(model.credentials[source] == .absent)
        #expect(harness.credentials.stored.isEmpty)
      }
      #expect(model.refreshFailures[source] == nil)
      #expect(model.accessRefusal(of: source) == nil)
      #expect(harness.site.authorizations.isEmpty)
      #expect(!model.needsAttention(source))
    }
  }

  @Test("should drop the failure with the state it spoke of when the address is back")
  func shouldDropAStaleFailure() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    let source = try await harness.addSource()
    let here = try await harness.summary(source)
    let model = SourcesModel(service: harness.service())
    #expect(model.save(.bearer("saved"), for: here))
    try await harness.moveSource(source, to: Self.moved)
    await model.refresh(try await harness.summary(source))
    #expect(model.refreshFailures[source] != nil)

    try await harness.moveSource(source, to: CatalogSite.base)
    await model.loadFacts(here)
    #expect(model.credentials[source] == .token)
    #expect(model.refreshFailures[source] == nil)
  }

  @Test("should drop the old address's refresh failure when the address changes and the saved state does not")
  func shouldDropAFailureOfTheOldAddress() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    harness.site.fail("index.json")
    let source = try await harness.addSource()
    let here = try await harness.summary(source)
    let model = SourcesModel(service: harness.service())
    await model.loadFacts(here)
    await model.refresh(here)
    await model.loadFacts(here)
    #expect(model.refreshFailures[source]?.detail == "catalog.unavailable")

    try await harness.moveSource(source, to: Self.moved)
    await model.loadFacts(try await harness.summary(source))
    #expect(model.credentials[source] == .absent)
    #expect(model.refreshFailures[source] == nil)
  }

  @Test("should not show a refresh failure that arrives after the address it was for has changed")
  func shouldDropALateFailureOfTheOldAddress() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    harness.site.fail("index.json")
    harness.site.hold("index.json")
    let source = try await harness.addSource()
    let model = SourcesModel(service: harness.service())
    let observer = Task { await model.observe() }
    defer { observer.cancel() }
    try await LibraryHarness.eventually { model.source(source) != nil }
    let here = try #require(model.source(source))
    let refresh = Task { await model.refresh(here) }
    try await LibraryHarness.eventually { harness.site.requests(to: "index.json") == 1 }
    try await harness.moveSource(source, to: Self.moved)
    try await LibraryHarness.eventually { model.source(source)?.url.text == Self.moved }
    harness.site.release("index.json")
    await refresh.value
    #expect(model.refreshFailures[source] == nil)
    #expect(model.refreshing.isEmpty)
  }

  @Test("should neither show nor save under a new address what was typed under the old one")
  func shouldKeepWhatWasTypedToItsAddress() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    let source = try await harness.addSource()
    let here = try await harness.summary(source)
    let model = SourcesModel(service: harness.service())
    await model.loadFacts(here)
    model.edit(Self.typed(.token), of: here)
    try await harness.moveSource(source, to: Self.moved)
    let there = try await harness.summary(source)
    #expect(model.accessForm(of: there) == SourceAccessForm())

    await model.loadFacts(there)
    #expect(model.credentials[source] == .absent)
    #expect(model.accessForm(of: here) == SourceAccessForm())

    #expect(model.save(.bearer("pressed"), for: here))
    #expect(harness.credentials.addresses == [source: here.url])
    await model.loadFacts(there)
    #expect(model.credentials[source] == .elsewhere)
  }

  @Test("should ask for the kind the new address takes, and never offer the saved region")
  func shouldAskForTheKindOfTheAddress() throws {
    let expected: [(String, SourceAccessForm.Kind)] = [
      (Self.moved, .token), ("https://novels.s3.eu-west-1.amazonaws.com/", .keys), (GitHubFixture.address, .token),
    ]
    for (address, kind) in expected {
      #expect(SourceAccessForm().kind(for: SourceAccess(url: try CatalogFixture.url(address), state: .elsewhere)) == kind)
    }
  }

  @Test("should tell the owner where to mend it, in Browse and in Updates, without either address")
  func shouldLeadToTheSource() {
    let presented = CatalogErrors.presented(CatalogError.credentialForAnotherAddress)
    #expect(presented.detail == Self.elsewhere)
    #expect(presented.headline.contains("for another address") && presented.headline.contains("Settings"))
    #expect(UpdateErrors.presented(UpdateError.catalog(.credentialForAnotherAddress)) == presented)
    #expect(UpdateErrors.advice(forCode: Self.elsewhere) == "\(presented.headline) Code: \(Self.elsewhere)")
    #expect(UpdateErrors.advice(forCode: "catalog.unavailable") == nil)
  }

  @Test("should forget a removed catalog's credential, whatever address it was saved for, and give a catalog added again none")
  func shouldForgetWithTheSource() async throws {
    let harness = try CatalogHarness()
    defer { harness.tearDown() }
    let source = try await harness.addSource()
    let service = harness.service()
    try harness.credentials.save(.bearer("saved"), for: source, at: try CatalogFixture.url())
    try await harness.moveSource(source, to: Self.moved)
    try await service.remove(source)
    #expect(harness.credentials.stored.isEmpty)

    try harness.credentials.save(.bearer("left"), for: source, at: try CatalogFixture.url())
    let again = try await harness.addSource()
    #expect(again != source)
    #expect(service.credentialState(of: try await harness.summary(again)) == .absent)
  }
}
