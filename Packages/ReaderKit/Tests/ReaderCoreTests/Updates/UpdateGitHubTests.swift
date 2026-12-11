import Foundation
import Testing

@testable import ReaderCore

@Suite("UpdateEngine on GitHub", TestTimeLimit.standard)
struct UpdateGitHubTests {
  private static func credentials() -> FixedCredentials { FixedCredentials(token: "github_pat_\(UUID().uuidString.lowercased())") }

  private static func checkedThrough(_ harness: UpdateHarness) async throws -> Int64? {
    try await harness.engine().ledger.snapshot().sources[harness.source]?.checkedThrough
  }

  @Test func shouldFollowDownloadCheckAndUpdateThroughTheContentsAPIOnly() async throws {
    try await UpdateHarness.run(at: GitHubFront.address) { harness in
      let front = GitHubFront(harness.site.server)
      let engine = harness.engine(through: front, credentials: Self.credentials())
      let first = SiteNovel()
      try harness.site.publish([first])
      try await harness.followAndDownload(first, through: engine)
      let revised = first.with {
        $0.revision = "rev-2"
        $0.chapters.append(.numbered(3, "# Ebb\n\nThe tide went out."))
      }
      try harness.site.publish([revised])
      let update = try #require(try await engine.check().available.first)
      #expect(try await engine.apply(update).requestedFiles == 1)
      #expect(front.strays.isEmpty)
      #expect(front.requests.allSatisfy { $0.value(forHTTPHeaderField: "Accept") == "application/vnd.github.raw+json" })
      #expect(try await harness.book(revised)?.revision == "rev-2")
    }
  }

  @Test(
    arguments: [
      (401, "catalog.token_rejected"), (403, "catalog.repository_refused"), (404, "catalog.repository_not_found"), (429, "catalog.unavailable"),
      (410, "catalog.unexpected_status"),
    ])
  func shouldHoldBackTheCheckAndKeepEveryNovelWhenGitHubRefuses(_ status: Int, _ code: String) async throws {
    try await UpdateHarness.run(at: GitHubFront.address) { harness in
      let front = GitHubFront(harness.site.server)
      let novel = SiteNovel()
      try harness.site.publish([novel])
      let engine = harness.engine(through: front, credentials: Self.credentials())
      try await harness.followAndDownload(novel, through: engine)
      _ = try await engine.check()
      let before = try await Self.checkedThrough(harness)
      #expect(before != nil)

      try harness.site.publish([novel.with { $0.revision = "rev-2" }])
      front.answerEverything(.init(status: status))
      let report = try await engine.check()
      #expect(report.failures.map(\.error.code) == [code])
      #expect(report.failures.allSatisfy { $0.novel == nil })
      #expect(report.checkedSources.isEmpty)
      #expect(try await Self.checkedThrough(harness) == before)
      #expect(try await engine.workStatuses().allSatisfy { !$0.isNotInCatalog })

      front.answerEverything(nil)
      let later = harness.engine(through: front, credentials: Self.credentials())
      #expect(try await later.check().available.map(\.revision) == ["rev-2"])
    }
  }

  @Test func shouldNotCountANovelAsGoneWhenItsManifestIsLimited() async throws {
    try await UpdateHarness.run(at: GitHubFront.address) { harness in
      let front = GitHubFront(harness.site.server)
      let novel = SiteNovel()
      try harness.site.publish([novel])
      let engine = harness.engine(through: front, credentials: Self.credentials())
      try await harness.followAndDownload(novel, through: engine)
      _ = try await engine.check()
      let before = try await Self.checkedThrough(harness)
      try harness.site.publish([novel.with { $0.revision = "rev-2" }])
      front.answer(novel.manifestPath, .init(status: 403, headers: ["x-ratelimit-remaining": "0"]))
      #expect(try await engine.check().failures.map(\.error.code) == ["catalog.unavailable"])
      #expect(try await Self.checkedThrough(harness) == before)
      #expect(try await engine.workStatuses().allSatisfy { !$0.isNotInCatalog })
    }
  }

  @Test(arguments: [false, true], [false, true])
  func shouldOfferTheUpdateOnceAccessReturnsWhenItWasLostDuringACheck(_ feedIsCrowded: Bool, _ ignoresValidators: Bool) async throws {
    try await UpdateHarness.run(at: GitHubFront.address) { harness in
      let front = GitHubFront(harness.site.server)
      if ignoresValidators { front.ignoreValidators() }
      let novel = SiteNovel()
      try harness.site.publish([novel])
      let engine = harness.engine(through: front, credentials: Self.credentials())
      try await harness.followAndDownload(novel, through: engine)
      _ = try await engine.check()
      let before = try await Self.checkedThrough(harness)
      try harness.site.publish([novel.with { $0.revision = "rev-2" }])
      if feedIsCrowded { try harness.site.crowdFeed() }

      front.onArrival(of: novel.manifestPath) { front.answerEverything(.init(status: 404)) }
      let report = try await engine.check()
      #expect(report.failures.map(\.error.code) == ["catalog.repository_not_found"])
      #expect(report.failures.allSatisfy { $0.novel == nil })
      #expect(report.checkedSources.isEmpty)
      #expect(try await Self.checkedThrough(harness) == before)
      #expect(try await engine.workStatuses().allSatisfy { !$0.isNotInCatalog })

      front.answerEverything(nil)
      let later = try await engine.check()
      #expect(later.failures.isEmpty)
      #expect(later.available.map(\.revision) == ["rev-2"])
      #expect(try await Self.checkedThrough(harness) == harness.site.newestChange)
      #expect(try await engine.sourceStatuses().allSatisfy { $0.failureCode == nil })
      #expect(try await engine.workStatuses().allSatisfy { $0.failureCode == nil })
    }
  }

  @Test(arguments: [false, true]) func shouldStillCountARemovedNovelAsGone(_ ignoresValidators: Bool) async throws {
    try await UpdateHarness.run(at: GitHubFront.address) { harness in
      let front = GitHubFront(harness.site.server)
      if ignoresValidators { front.ignoreValidators() }
      let novel = SiteNovel()
      let other = SiteNovel(id: "lantern-keeper-77aa", title: "Lantern Keeper")
      try harness.site.publish([novel, other])
      let engine = harness.engine(through: front, credentials: Self.credentials())
      try await harness.followAndDownload(novel, through: engine)
      try await harness.followAndDownload(other, through: engine)
      try harness.site.publish([other.with { $0.revision = "rev-2" }])
      harness.site.fail(novel.manifestPath, status: 404)
      let sent = front.paths().count

      let report = try await engine.check()
      #expect(report.failures.map(\.error.code) == ["reader_update.not_in_catalog"])
      #expect(report.available.map(\.novel.text) == [other.id])
      #expect(try await Self.checkedThrough(harness) == harness.site.newestChange)
      #expect(try await engine.workStatuses().first { $0.novel.text == novel.id }?.isNotInCatalog == true)
      #expect(front.paths().dropFirst(sent).filter { $0 == "index.json" }.count == 2)
    }
  }

  @Test func shouldStartOverWhenAPushMovesAManifestDuringACheck() async throws {
    try await UpdateHarness.run(at: GitHubFront.address) { harness in
      let front = GitHubFront(harness.site.server)
      let novel = SiteNovel()
      try harness.site.publish([novel])
      let engine = harness.engine(through: front, credentials: Self.credentials())
      try await harness.followAndDownload(novel, through: engine)
      let revised = novel.with { $0.revision = "rev-2" }
      try harness.site.publish([revised])
      front.onArrival(of: revised.manifestPath) { try Self.move(revised, to: "v2", on: harness.site) }

      let report = try await engine.check()
      #expect(report.failures.isEmpty)
      #expect(report.available.map(\.revision) == ["rev-2"])
      #expect(try await Self.checkedThrough(harness) == harness.site.newestChange)
    }
  }

  @Test func shouldHoldBackTheCheckWhenPushesKeepMovingAManifest() async throws {
    try await UpdateHarness.run(at: GitHubFront.address) { harness in
      let front = GitHubFront(harness.site.server)
      let novel = SiteNovel()
      try harness.site.publish([novel])
      let engine = harness.engine(through: front, credentials: Self.credentials())
      try await harness.followAndDownload(novel, through: engine)
      _ = try await engine.check()
      let before = try await Self.checkedThrough(harness)
      let revised = novel.with { $0.revision = "rev-2" }
      let moved = revised.with { $0.directory = "v2" }
      try harness.site.publish([revised])
      front.onArrival(of: revised.manifestPath) { try Self.move(revised, to: "v2", on: harness.site) }
      front.onArrival(of: moved.manifestPath) { try Self.move(moved, to: "v3", on: harness.site) }

      #expect(try await engine.check().failures.map(\.error.code) == ["catalog.not_found"])
      #expect(try await Self.checkedThrough(harness) == before)
      #expect(try await engine.workStatuses().allSatisfy { !$0.isNotInCatalog })
      let later = try await engine.check()
      #expect(later.failures.isEmpty)
      #expect(later.available.map(\.revision) == ["rev-2"])
    }
  }

  @Test func shouldAskNoOtherCatalogForItsIndexAgain() async throws {
    try await UpdateHarness.run { harness in
      let novel = SiteNovel()
      try harness.site.publish([novel])
      try await harness.followAndDownload(novel)
      harness.site.fail(novel.manifestPath, status: 404)
      let asked = harness.site.requests(to: "index.json")
      #expect(try await harness.engine().check().failures.map(\.error.code) == ["reader_update.not_in_catalog"])
      #expect(harness.site.requests(to: "index.json") == asked + 1)
    }
  }

  private static func move(_ novel: SiteNovel, to directory: String, on site: UpdateSite) throws {
    try site.publish([novel.with { $0.directory = directory }])
    site.fail(novel.manifestPath, status: 404)
  }

  @Test func shouldReportAMissingTokenAsTheSourcesFailureAndSendNothing() async throws {
    try await UpdateHarness.run(at: GitHubFront.address) { harness in
      let front = GitHubFront(harness.site.server)
      let novel = SiteNovel()
      try harness.site.publish([novel])
      try await harness.followAndDownload(novel, through: harness.engine(through: front, credentials: Self.credentials()))
      let sent = front.requests.count
      let report = try await harness.engine(through: front).check()
      #expect(report.failures.map(\.error.code) == ["catalog.token_missing"])
      #expect(front.requests.count == sent)
    }
  }
}
