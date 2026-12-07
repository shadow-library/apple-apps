import Foundation
import ShadowReading
import Testing

@testable import ReaderCore

@Suite("NovelFeed and UpdatesCheck", TestTimeLimit.quick)
struct NovelFeedTests {
  private typealias F = CatalogFixtures
  private static let published: Int64 = 1_000_000

  private static func manifest(_ chapters: [(String, Int, String)], bundle: Bool = false, images: [String] = []) throws -> NovelManifest {
    let listed = try chapters.map { id, number, text in try F.chapter(id, number: number, text: text).0 }
    let bundled = try bundle ? NovelManifest.Bundle(path: F.path("n.shadownovel"), bytes: 10, sha256: try ReaderStoreFixture.hash("e")) : nil
    let pictures = try images.map { hash in
      NovelManifest.Image(id: "i-\(hash)", role: .scene, sha256: try ReaderStoreFixture.hash(Character(hash)), path: try F.path("images/\(hash).jpg"))
    }
    return NovelManifest(id: try ReaderStoreFixture.novel(), revision: "r2", status: .ongoing, bundle: bundled, chapters: listed, images: pictures)
  }

  private static func stored(_ id: String?, _ number: Int, _ text: String) throws -> StoredChapter {
    StoredChapter(id: id, number: number, sha256: try F.digest(of: Data(text.utf8)).hex)
  }

  @Test func shouldPlanNewChangedRemovedAndSameChaptersByID() throws {
    let manifest = try Self.manifest([("c-1", 1, "one"), ("c-2", 2, "two, revised"), ("c-4", 3, "four")])
    let stored = [try Self.stored("c-1", 1, "one"), try Self.stored("c-2", 2, "two"), try Self.stored("c-3", 3, "three")]
    let plan = NovelFeed.plan(stored: stored, manifest: manifest)
    #expect(plan.diff.sameCount == 1)
    #expect(plan.diff.changedCount == 1)
    #expect(plan.diff.newCount == 1)
    #expect(plan.diff.removedCount == 1)
    #expect(plan.downloads.map(\.id.text) == ["c-2", "c-4"])
    #expect(plan.removed.map(\.id) == ["c-3"])
    #expect(plan.bytesToDownload == "two, revised".utf8.count + "four".utf8.count)
    #expect(!plan.usesNumberIdentity)
    #expect(!plan.isUpToDate)
    #expect(plan.bundle == nil)
    #expect(plan.revision == "r2")
  }

  @Test func shouldKeepAReorderedChapterWithTheSameContentAsSame() throws {
    let manifest = try Self.manifest([("c-2", 1, "two"), ("c-1", 2, "one")])
    let plan = NovelFeed.plan(stored: [try Self.stored("c-1", 1, "one"), try Self.stored("c-2", 2, "two")], manifest: manifest)
    #expect(plan.isUpToDate)
    #expect(plan.downloads.isEmpty)
    #expect(plan.diff.renumberedCount == 2)
  }

  @Test func shouldFallBackToChapterNumbersForChaptersStoredWithoutIDs() throws {
    let manifest = try Self.manifest([("c-1", 1, "one"), ("c-2", 2, "two, revised"), ("c-3", 3, "three")])
    let plan = NovelFeed.plan(stored: [try Self.stored(nil, 1, "one"), try Self.stored(nil, 2, "two")], manifest: manifest)
    #expect(plan.usesNumberIdentity)
    #expect(plan.diff.sameCount == 1)
    #expect(plan.downloads.map(\.id.text) == ["c-2", "c-3"])
    #expect(plan.removed.isEmpty)
  }

  @Test func shouldOfferTheBundleOnlyForAFirstDownload() throws {
    let manifest = try Self.manifest([("c-1", 1, "one")], bundle: true)
    #expect(NovelFeed.plan(stored: [], manifest: manifest).bundle == manifest.bundle)
    #expect(NovelFeed.plan(stored: [try Self.stored("c-0", 1, "zero")], manifest: manifest).bundle == nil)
  }

  @Test func shouldPlanOnlyImagesWhoseContentIsNotStored() throws {
    let manifest = try Self.manifest([("c-1", 1, "one")], images: ["a", "b", "a"])
    let plan = NovelFeed.plan(stored: [try Self.stored("c-1", 1, "one")], storedImages: [try ReaderStoreFixture.hash("b")], manifest: manifest)
    #expect(plan.images.map(\.id) == ["i-a"])
    #expect(!plan.isUpToDate)
  }

  @Test func shouldMapDownloadsByChapterIDAndReportARevisionChange() throws {
    let manifest = try Self.manifest([("c-3", 1, "three"), ("c-1", 2, "one"), ("c-2", 3, "two, revised")])
    let stored = [try Self.stored("c-1", 1, "one"), try Self.stored("c-2", 2, "two")]
    let plan = NovelFeed.plan(stored: stored, storedRevision: "r2", manifest: manifest)
    #expect(plan.downloads.map(\.id.text) == ["c-3", "c-2"])
    #expect(!plan.revisionChanged)
    let metadataOnly = NovelFeed.plan(stored: [try Self.stored("c-1", 1, "one")], storedRevision: "r1", manifest: try Self.manifest([("c-1", 1, "one")]))
    #expect(metadataOnly.isUpToDate)
    #expect(metadataOnly.revisionChanged)
  }

  private static func change(_ id: String, _ revision: String, at millis: Int64) throws -> UpdatesFeed.Change {
    UpdatesFeed.Change(id: try ReaderStoreFixture.novel(id), revision: revision, chapters: 1, atMillis: millis)
  }

  @Test func shouldFetchOnlyFollowedNovelsWhoseRevisionTheFeedChanged() throws {
    let feed = UpdatesFeed(changes: [try Self.change("a", "a2", at: 300), try Self.change("a", "a1", at: 100), try Self.change("b", "b1", at: 200)])
    let followed = [
      FollowedNovel(id: try ReaderStoreFixture.novel("a"), revision: "a1"), FollowedNovel(id: try ReaderStoreFixture.novel("b"), revision: "b1"),
      FollowedNovel(id: try ReaderStoreFixture.novel("c"), revision: "c1"), FollowedNovel(id: try ReaderStoreFixture.novel("d"), revision: nil),
    ]
    let decision = UpdatesCheck.changed(followed: followed, feed: feed, checkedThrough: 50, indexUpdatedAtMillis: Self.published)
    #expect(decision.feedCoversCheck)
    #expect(decision.fetch.map(\.text) == ["a", "d"])
    #expect(decision.upToDate.map(\.text) == ["b", "c"])
    #expect(decision.checkedThrough == 300)
  }

  @Test func shouldFetchEveryManifestWhenTheFeedNoLongerReachesTheLastCheck() throws {
    let full = UpdatesFeed(changes: try (0..<UpdatesFeed.capacity).map { try Self.change("n-\($0)", "r", at: Int64(1_000 + $0)) })
    let followed = [FollowedNovel(id: try ReaderStoreFixture.novel("z"), revision: "z1")]
    #expect(!UpdatesCheck.changed(followed: followed, feed: full, checkedThrough: 999, indexUpdatedAtMillis: Self.published).feedCoversCheck)
    #expect(!UpdatesCheck.changed(followed: followed, feed: full, checkedThrough: 1_000, indexUpdatedAtMillis: Self.published).feedCoversCheck)
    #expect(UpdatesCheck.changed(followed: followed, feed: full, checkedThrough: 1_001, indexUpdatedAtMillis: Self.published).upToDate.map(\.text) == ["z"])
    #expect(UpdatesCheck.changed(followed: followed, feed: full, checkedThrough: nil, indexUpdatedAtMillis: Self.published).fetch.map(\.text) == ["z"])
    #expect(UpdatesCheck.changed(followed: followed, feed: nil, checkedThrough: 5_000, indexUpdatedAtMillis: Self.published).fetch.map(\.text) == ["z"])
    let short = UpdatesFeed(changes: [try Self.change("a", "a1", at: 10)])
    #expect(UpdatesCheck.changed(followed: followed, feed: short, checkedThrough: nil, indexUpdatedAtMillis: Self.published).fetch.map(\.text) == ["z"])
    #expect(UpdatesCheck.changed(followed: followed, feed: short, checkedThrough: 1, indexUpdatedAtMillis: Self.published).upToDate.map(\.text) == ["z"])
  }

  @Test func shouldJudgeCapacityByEveryListedChangeAndKeepThatCountInTheMirror() throws {
    let readable = try (0..<(UpdatesFeed.capacity - 1)).map { try Self.change("n-\($0)", "r", at: Int64(1_000 + $0)) }
    let listed = try F.json(readable).dropLast() + Data(#",{"id":"","revision":"r","chapters":1,"at":"2026-12-06T08:00:00Z"}]"#.utf8)
    let feed = try UpdatesFeed.decode(listed)
    #expect(feed.changes.count == UpdatesFeed.capacity - 1)
    #expect(feed.listed == UpdatesFeed.capacity)
    #expect(!feed.covers(since: 5_000))
    let reread = try UpdatesFeed.decode(try F.json(feed))
    #expect(reread == feed)
    #expect(UpdatesFeed(changes: [try Self.change("a", "a1", at: 10)], listed: 2).covers(since: 5) == false)
  }

  @Test func shouldNotLetAChangeFromTheFutureMoveTheCheckForward() throws {
    let day: Int64 = 24 * 60 * 60 * 1_000
    let feed = UpdatesFeed(changes: [try Self.change("a", "a2", at: Self.published - 10), try Self.change("b", "b2", at: Self.published + 2 * day)])
    let followed = [FollowedNovel(id: try ReaderStoreFixture.novel("a"), revision: "a1")]
    #expect(UpdatesCheck.changed(followed: followed, feed: feed, checkedThrough: 1, indexUpdatedAtMillis: Self.published).checkedThrough == Self.published - 10)
    #expect(feed.newestMillis(publishedAt: Self.published + day) == Self.published + 2 * day)
    #expect(UpdatesCheck.changed(followed: followed, feed: nil, checkedThrough: 42, indexUpdatedAtMillis: Self.published).checkedThrough == 42)
  }
}
