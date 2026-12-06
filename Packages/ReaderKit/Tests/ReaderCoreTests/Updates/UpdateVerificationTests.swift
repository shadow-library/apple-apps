import Foundation
import Testing

@testable import ReaderCore

@Suite("UpdateEngine verification", TestTimeLimit.standard)
struct UpdateVerificationTests {
  private typealias Fixture = ReaderStoreFixture

  enum ManifestFailure: String, CaseIterable, Sendable {
    case malformed
    case identityMismatch
    case notFound
    case unavailable
    case unauthorized

    var code: String {
      switch self {
      case .malformed: "catalog.malformed"
      case .identityMismatch: "catalog.identity_mismatch"
      case .notFound: "reader_update.not_in_catalog"
      case .unavailable: "catalog.unavailable"
      case .unauthorized: "catalog.unauthorized"
      }
    }

    var holdsBackCheck: Bool { self == .unavailable || self == .unauthorized }

    func inflict(on site: UpdateSite, novel: SiteNovel, other: SiteNovel) throws {
      switch self {
      case .malformed: site.server.serve(novel.manifestPath, Data("{".utf8))
      case .identityMismatch: site.server.serve(novel.manifestPath, try CatalogFixtures.json(site.manifest(other)))
      case .notFound: site.fail(novel.manifestPath, status: 404)
      case .unavailable: site.fail(novel.manifestPath)
      case .unauthorized: site.fail(novel.manifestPath, status: 401)
      }
    }
  }

  private static let first = SiteNovel()
  private static let other = SiteNovel(id: "lantern-keeper-77aa", title: "Lantern Keeper")
  private static let second = first.with {
    $0.revision = "rev-2"
    $0.chapters.append(FixtureChapter.numbered(3, "# Low Water\n\nThe harbour emptied overnight."))
  }

  private static func state(of novel: SiteNovel, in engine: UpdateEngine) async throws -> UpdateItemState? {
    try await engine.list().items.first { $0.novel.text == novel.id }?.state
  }

  @Test func shouldKeepARevisionThisDeviceNeverSawOnceTheFeedNoLongerNamesTheNovel() async throws {
    try await UpdateHarness.run { harness in
      try harness.site.publish([Self.first])
      let engine = harness.engine()
      try await engine.follow(try harness.site.entry(Self.first), from: harness.source)
      try await harness.importDirectly(Self.first.with { $0.revision = "local-9" })
      try harness.site.publish([Self.second])
      try harness.site.dropFromFeed(Self.first)

      let report = try await engine.check()
      #expect(report.available.isEmpty)
      #expect(report.failures.isEmpty)
      #expect(try await engine.available().isEmpty)
      #expect(try await Self.state(of: Self.first, in: engine) == .localRevision)
      #expect(try await engine.check().available.isEmpty)

      let replacing = try await engine.update(for: try Fixture.novel(Self.first.id))
      #expect(replacing.replacesLocalRevision)
      #expect(replacing.revision == "rev-2")
      #expect(try await harness.book(Self.first)?.revision == "local-9")
    }
  }

  @Test func shouldOfferAChangeTheFeedListsAfterARevisionThisDeviceNeverSaw() async throws {
    try await UpdateHarness.run { harness in
      try harness.site.publish([Self.first])
      let engine = harness.engine()
      try await engine.follow(try harness.site.entry(Self.first), from: harness.source)
      try await harness.importDirectly(Self.first.with { $0.revision = "local-9" })
      #expect(try await engine.check().available.isEmpty)
      #expect(try await Self.state(of: Self.first, in: engine) == .localRevision)

      try harness.site.publish([Self.second])
      let update = try #require(try await engine.check().available.first)
      #expect(update.revision == "rev-2")
      #expect(!update.replacesLocalRevision)
      try await engine.apply(update)
      #expect(try await harness.book(Self.first)?.revision == "rev-2")
    }
  }

  @Test func shouldCheckContentThatSyncBroughtBeforeCallingItUpToDate() async throws {
    try await UpdateHarness.run { harness in
      try harness.site.publish([Self.first, Self.other])
      try await harness.followAndDownload(Self.other)
      let engine = harness.engine()
      try await engine.follow(try harness.site.entry(Self.first), from: harness.source)
      _ = try await engine.check()
      try harness.site.dropFromFeed(Self.first)
      try await harness.importDirectly(Self.first)

      try await Self.expectVerifiedOnce(Self.first, by: engine, harness: harness)
    }
  }

  @Test func shouldCheckANovelFollowedAgain() async throws {
    try await UpdateHarness.run { harness in
      try harness.site.publish([Self.first, Self.other])
      try await harness.followAndDownload(Self.first)
      try await harness.followAndDownload(Self.other)
      let engine = harness.engine()
      _ = try await engine.check()
      let writes = LibraryWrites(stores: harness.stores, clock: { UpdateHarness.now })
      try await writes.follow(try Fixture.novel(Self.first.id), false)
      _ = try await engine.check()
      try await writes.follow(try Fixture.novel(Self.first.id), true)
      try harness.site.dropFromFeed(Self.first)

      try await Self.expectVerifiedOnce(Self.first, by: engine, harness: harness)
    }
  }

  @Test func shouldCheckAFileImportedAndThenFollowed() async throws {
    try await UpdateHarness.run { harness in
      try harness.site.publish([Self.first, Self.other])
      try await harness.followAndDownload(Self.other)
      let engine = harness.engine()
      _ = try await engine.check()
      try harness.site.dropFromFeed(Self.first)
      try await harness.importDirectly(Self.first)
      try await engine.follow(try harness.site.entry(Self.first), from: harness.source)

      try await Self.expectVerifiedOnce(Self.first, by: engine, harness: harness)
    }
  }

  @Test(arguments: ManifestFailure.allCases)
  func shouldHoldBackTheCheckedInstantOnlyWhenTheCatalogCouldNotBeReached(_ failure: ManifestFailure) async throws {
    try await UpdateHarness.run { harness in
      try harness.site.publish([Self.first, Self.other])
      try await harness.followAndDownload(Self.first)
      try await harness.followAndDownload(Self.other)
      try harness.site.publish([Self.second, Self.other.with { $0.revision = "rev-2" }])
      try failure.inflict(on: harness.site, novel: Self.first, other: Self.other)
      let engine = harness.engine()

      let report = try await engine.check()
      #expect(report.available.map(\.novel.text) == [Self.other.id])
      #expect(report.failures.map(\.error.code) == [failure.code])
      #expect(try await engine.workStatuses().first { $0.novel.text == Self.first.id }?.failureCode == failure.code)
      let checkedThrough = try await engine.sourceStatuses().first?.checkedThrough
      #expect(checkedThrough == (failure.holdsBackCheck ? nil : harness.site.newestChange))
    }
  }

  private static func expectVerifiedOnce(_ novel: SiteNovel, by engine: UpdateEngine, harness: UpdateHarness) async throws {
    #expect(try await state(of: novel, in: engine) == .notChecked)
    let manifests = harness.site.requests(to: novel.manifestPath)
    let report = try await engine.check()
    #expect(report.failures.isEmpty)
    #expect(harness.site.requests(to: novel.manifestPath) == manifests + 1)
    #expect(try await state(of: novel, in: engine) == .upToDate)
    _ = try await engine.check()
    #expect(harness.site.requests(to: novel.manifestPath) == manifests + 1)
  }
}
