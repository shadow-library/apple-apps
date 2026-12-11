import Foundation
import ShadowKeychain
import ShadowSyncS3
import ShadowTestSupport
import Testing

@testable import ReaderCore

@Suite("Updates from a catalog whose address changed", TestTimeLimit.standard)
struct UpdateCredentialBindingTests {
  enum Kind: CaseIterable {
    case token, keys, gitHub, oldToken

    var address: String { self == .gitHub ? GitHubFront.address : CatalogFixtures.base }
    var moved: String { self == .gitHub ? "https://github.com/mallory/novels/tree/main/library/" : "https://evil.example/library/" }
  }

  private static let elsewhere = "catalog.credential_for_another_address"

  private static func saved(_ kind: Kind, for harness: UpdateHarness) throws -> KeychainCatalogCredentials {
    let store = InMemorySecureStore()
    let credentials = KeychainCatalogCredentials(store: store)
    let address = try CatalogFixtures.sourceURL(kind.address)
    switch kind {
    case .token, .gitHub: try credentials.save(.bearer("token-\(UUID().uuidString)"), for: harness.source, at: address)
    case .keys:
      try credentials.save(.s3(try S3Credentials(accessKeyID: "AKIAPROOFEXAMPLE0001", secretAccessKey: "proofSecret"), region: "us-east-1"), for: harness.source, at: address)
    case .oldToken: try store.setString("token-\(UUID().uuidString)", forKey: harness.source.uuidString.lowercased())
    }
    return credentials
  }

  private static func code(_ body: () async throws -> Void) async -> String? {
    do {
      try await body()
      return nil
    } catch {
      return (error as? UpdateError)?.code
    }
  }

  @Test(arguments: Kind.allCases) func shouldSendNothingAndHoldEverythingBackUntilTheAddressOrTheCredentialIsRight(_ kind: Kind) async throws {
    try await UpdateHarness.run(at: kind.address) { harness in
      let server = harness.site.server
      let wire = kind == .gitHub ? ProofWire(GitHubFront(server)) { $0.absoluteString } : ProofWire(server) { $0.absoluteString }
      let credentials = try Self.saved(kind, for: harness)
      let engine = harness.engine(through: wire, credentials: credentials)
      let novel = SiteNovel()
      let id = try ReaderStoreFixture.novel(novel.id)
      try harness.site.publish([novel])
      try await harness.followAndDownload(novel, through: engine)
      _ = try await engine.check()
      let before = try #require(try await engine.ledger.snapshot().sources[harness.source]?.checkedThrough)

      let revised = novel.with {
        $0.revision = "rev-2"
        $0.chapters.append(.numbered(3, "# Ebb\n\nThe tide went out."))
      }
      try harness.site.publish([revised])
      let planned = try await engine.update(for: id)
      let asked = wire.mark

      try await harness.moveSource(to: kind.moved)
      let report = try await engine.check()
      #expect(report.failures.map(\.error.code) == [Self.elsewhere])
      #expect(report.failures.allSatisfy { $0.novel == nil })
      #expect(report.checkedSources.isEmpty)
      #expect(await Self.code { _ = try await engine.apply(planned) } == Self.elsewhere)
      #expect(wire.mark == asked)
      #expect(try await engine.sourceStatuses().map(\.failureCode) == [Self.elsewhere])
      #expect(try await engine.ledger.snapshot().sources[harness.source]?.checkedThrough == before)
      #expect(try await engine.workStatuses().allSatisfy { !$0.isNotInCatalog })
      #expect(try await harness.book(novel)?.revision == novel.revision)

      try await harness.moveSource(to: kind.address)
      #expect(try await engine.check().available.map(\.revision) == ["rev-2"])
      #expect(try await engine.apply(planned).revision == "rev-2")
      #expect(try await engine.sourceStatuses().allSatisfy { $0.failureCode == nil })
    }
  }

  @Test func shouldHoldTheCheckBackWhenTheCredentialIsForAnotherAddressByTheTimeAManifestIsRead() async throws {
    try await UpdateHarness.run(at: GitHubFront.address) { harness in
      let front = GitHubFront(harness.site.server)
      let credentials = try Self.saved(.gitHub, for: harness)
      let engine = harness.engine(through: front, credentials: credentials)
      let novel = SiteNovel()
      try harness.site.publish([novel])
      try await harness.followAndDownload(novel, through: engine)
      _ = try await engine.check()
      let before = try #require(try await engine.ledger.snapshot().sources[harness.source]?.checkedThrough)
      try harness.site.publish([novel.with { $0.revision = "rev-2" }])

      let source = harness.source
      let here = try CatalogFixtures.sourceURL(GitHubFront.address)
      let elsewhere = try CatalogFixtures.sourceURL(Kind.gitHub.moved)
      front.onArrival(of: "updates.json") { try credentials.save(.bearer("n3w"), for: source, at: elsewhere) }
      let asked = front.paths().count
      let report = try await engine.check()
      #expect(Array(front.paths().dropFirst(asked)).last == "updates.json")
      #expect(report.failures.map(\.error.code) == [Self.elsewhere])
      #expect(report.failures.map(\.novel) == [try ReaderStoreFixture.novel(novel.id)])
      #expect(report.available.isEmpty)
      #expect(try await engine.ledger.snapshot().sources[source]?.checkedThrough == before)
      #expect(try await engine.workStatuses().allSatisfy { !$0.isNotInCatalog })

      try credentials.save(.bearer("again"), for: source, at: here)
      #expect(try await engine.check().available.map(\.revision) == ["rev-2"])
      #expect(try await engine.ledger.snapshot().sources[source]?.checkedThrough == harness.site.newestChange)
    }
  }

  @Test func shouldReadTheNewAddressOnceACredentialIsSavedForIt() async throws {
    try await UpdateHarness.run { harness in
      let credentials = try Self.saved(.token, for: harness)
      let engine = harness.engine(credentials: credentials)
      try harness.site.publish([SiteNovel()])
      try await harness.followAndDownload(SiteNovel(), through: engine)
      let moved = "https://moved.example.org/library/"
      try await harness.moveSource(to: moved)
      let asked = harness.site.server.requests.count
      try credentials.save(.bearer("n3w"), for: harness.source, at: try CatalogFixtures.sourceURL(moved))
      _ = try await engine.check()
      let sent = harness.site.server.requests.dropFirst(asked)
      #expect(!sent.isEmpty)
      #expect(sent.allSatisfy { $0.url?.host() == "moved.example.org" && $0.value(forHTTPHeaderField: "Authorization") == "Bearer n3w" })
    }
  }
}
