import Foundation
import ShadowReading
import ShadowTestSupport
import Testing

@testable import ReaderCore

@Suite("Catalog sample sites", TestTimeLimit.quick)
struct CatalogSampleSiteTests {
  private typealias F = CatalogFixtures

  private struct Site {
    let index: CatalogIndex
    let feed: UpdatesFeed
    let shards: [CatalogShard]
    let manifests: [NovelID: NovelManifest]
    let client: CatalogClient
    let files: [String: Data]

    var entries: [ShardEntry] { shards.flatMap(\.entries) }
  }

  private static func directory(_ name: String) -> URL {
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0..<4 { root.deleteLastPathComponent() }
    return root.appending(path: "Fixtures").appending(path: "catalog").appending(path: name, directoryHint: .isDirectory)
  }

  private static func files(in directory: URL) throws -> [String: Data] {
    let keys: [URLResourceKey] = [.isRegularFileKey]
    guard let walker = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: keys) else {
      throw ReaderFixtureError(description: "\(directory.path) cannot be read")
    }
    var files = [String: Data]()
    let prefix = directory.standardizedFileURL.path + "/"
    for case let url as URL in walker where try url.resourceValues(forKeys: Set(keys)).isRegularFile == true {
      files[String(url.standardizedFileURL.path.dropFirst(prefix.count))] = try Data(contentsOf: url)
    }
    return files
  }

  private static func load(_ name: String) async throws -> Site {
    let files = try files(in: directory(name))
    let server = CatalogServer()
    for (path, data) in files { server.serve(path, data, etag: "\"\(path)\"") }
    let client = try F.client(server)
    guard case .fetched(let index, _) = try await client.fetchIndex(validator: nil) else { throw ReaderFixtureError(description: "\(name) has no index") }
    let updates = try #require(index.updates)
    guard case .fetched(let feed, _) = try await client.fetchUpdates(updates, validator: nil) else { throw ReaderFixtureError(description: "\(name) has no updates") }
    var shards = [CatalogShard]()
    for shard in index.shards { shards.append(try await client.fetchShard(shard)) }
    var manifests = [NovelID: NovelManifest]()
    for entry in shards.flatMap(\.entries) {
      guard case .fetched(let manifest, _) = try await client.fetchNovelManifest(of: entry, validator: nil) else {
        throw ReaderFixtureError(description: "\(entry.id) has no manifest")
      }
      manifests[entry.id] = manifest
    }
    return Site(index: index, feed: feed, shards: shards, manifests: manifests, client: client, files: files)
  }

  private static func stored(_ manifest: NovelManifest?) -> [StoredChapter] {
    (manifest?.chapters ?? []).map { StoredChapter(id: $0.id.text, number: $0.number, sha256: $0.sha256.hex) }
  }

  @Test func shouldDecodeSiteV1WithoutSkippingAnything() async throws {
    let site = try await Self.load("site-v1")
    #expect(site.index.count == 3)
    #expect(site.index.shards.map(\.path.text).map { $0.replacing(/-[0-9a-f]{8}/, with: "") } == ["shards/0000.json.zip", "shards/0001.json"])
    #expect(site.index.shards.first?.path.isZip == true)
    #expect(site.index.shards.map(\.count) == [2, 1])
    #expect(site.shards.map(\.skipped) == [0, 0])
    #expect(site.feed.listed == site.feed.changes.count)
    #expect(site.feed.changes.count == 3)
    #expect(site.entries.map(\.id.text) == ["the-lantern-keeper", "treatise-on-the-salt-markets", "tsukikage-no-tabiji"])
    #expect(site.entries.map(\.chapters) == [3, 2, 3])
    #expect(site.entries.allSatisfy { $0.updatedAtMillis != nil && $0.words != nil })
    #expect(site.entries.map(\.language) == ["en", "en", "ja"])
  }

  @Test func shouldListEveryManifestFileWithTheSizeAndHashServed() async throws {
    let site = try await Self.load("site-v1")
    for manifest in site.manifests.values {
      for chapter in manifest.chapters {
        let data = try #require(site.files[chapter.path.text])
        #expect(data.count == chapter.bytes)
        #expect(try F.digest(of: data) == chapter.sha256)
      }
      for image in manifest.images {
        let data = try #require(site.files[image.path.text])
        #expect(data.count == image.bytes)
        #expect(try F.digest(of: data) == image.sha256)
      }
    }
    let lantern = try #require(site.manifests[try ReaderStoreFixture.novel("the-lantern-keeper")])
    #expect(lantern.images.map(\.role.rawValue) == ["cover", "scene"])
    #expect(lantern.images.last?.chapter?.text == "lk-arrival")
    #expect(site.entries.first?.cover == lantern.images.first?.path)
  }

  @Test func shouldDownloadAVerifiedChapterThroughTheClient() async throws {
    let site = try await Self.load("site-v1")
    let tsukikage = try #require(site.manifests[try ReaderStoreFixture.novel("tsukikage-no-tabiji")])
    let directory = try ReaderStoreFixture.temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let chapter = try #require(tsukikage.chapters.first)
    let file = try await site.client.fetchChapter(chapter, into: directory)
    #expect(try Data(contentsOf: file) == site.files[chapter.path.text])
    #expect(String(decoding: try Data(contentsOf: file), as: UTF8.self).hasPrefix("新月の夜"))
  }

  @Test func shouldDecodeSiteV2WithoutSkippingAnythingAndKeepEveryEarlierChange() async throws {
    let first = try await Self.load("site-v1")
    let second = try await Self.load("site-v2")
    #expect(second.shards.map(\.skipped) == [0, 0])
    #expect(second.feed.changes.count == 5)
    #expect(Set(first.feed.changes.map(\.atMillis)).count == 1)
    #expect(second.feed.changes.map(\.atMillis).min() == first.feed.changes.map(\.atMillis).max())
    #expect(second.index.updatedAtMillis > first.index.updatedAtMillis)
    #expect(second.feed.changes.allSatisfy { $0.atMillis <= second.index.updatedAtMillis })
  }

  @Test func shouldPlanTheNewChangedAndRemovedChaptersOfASecondPublish() async throws {
    let first = try await Self.load("site-v1")
    let second = try await Self.load("site-v2")
    let lantern = try ReaderStoreFixture.novel("the-lantern-keeper")
    let before = try #require(first.manifests[lantern])
    let after = try #require(second.manifests[lantern])
    let plan = NovelFeed.plan(stored: Self.stored(before), storedRevision: before.revision, manifest: after)
    #expect(plan.diff.sameCount == 1)
    #expect(plan.diff.changedCount == 1)
    #expect(plan.diff.newCount == 1)
    #expect(plan.diff.removedCount == 1)
    #expect(plan.downloads.map(\.id.text) == ["lk-first-night", "lk-mainland-letter"])
    #expect(plan.removed.map(\.id) == ["lk-storm-glass"])
    #expect(plan.revisionChanged)
    #expect(!plan.usesNumberIdentity)
  }

  @Test func shouldReadTheGalleryCaptionsAndPlacedScenesOfTheSecondPublish() async throws {
    let site = try await Self.load("site-v2")
    let lantern = try #require(site.manifests[try ReaderStoreFixture.novel("the-lantern-keeper")])
    #expect(lantern.gallery.map(\.name) == ["The Harbor", "The Storm Glass"])
    #expect(lantern.gallery.first?.firstChapter?.text == "lk-arrival")
    #expect(lantern.images.first { $0.id == "harbor-chart" }?.caption == "Drawn by the last keeper")
    #expect(lantern.images.first { $0.id == "harbor-chart" }?.file == nil)
    let scene = try #require(lantern.images.first { $0.id == "storm-glass" }?.file)
    let letter = try #require(lantern.chapters.first { $0.id.text == "lk-mainland-letter" })
    let text = String(decoding: try #require(site.files[letter.path.text]), as: UTF8.self)
    #expect(try MarkdownParser(localImageIDs: [scene]).parse(text).flatMap(\.images).map(\.source) == [.local(id: scene)])
  }

  @Test func shouldPlanAMetadataOnlyRevisionWithoutChapterChanges() async throws {
    let first = try await Self.load("site-v1")
    let second = try await Self.load("site-v2")
    let id = try ReaderStoreFixture.novel("tsukikage-no-tabiji")
    let before = try #require(first.manifests[id])
    let after = try #require(second.manifests[id])
    let plan = NovelFeed.plan(stored: Self.stored(before), storedRevision: before.revision, manifest: after)
    #expect(plan.revisionChanged)
    #expect(!plan.diff.hasChanges)
    #expect(plan.downloads.isEmpty)
    #expect(plan.isUpToDate)
    #expect(second.entries.first { $0.id == id }?.status == .completed)
    #expect(first.entries.first { $0.id == id }?.status == .ongoing)
  }

  @Test func shouldKeepAnUntouchedNovelByteIdenticalAcrossPublishes() async throws {
    let first = try await Self.load("site-v1")
    let second = try await Self.load("site-v2")
    let id = try ReaderStoreFixture.novel("treatise-on-the-salt-markets")
    let before = try #require(first.manifests[id])
    let after = try #require(second.manifests[id])
    #expect(before.revision == after.revision)
    #expect(first.files[first.entries.first { $0.id == id }?.novel.text ?? ""] == second.files[second.entries.first { $0.id == id }?.novel.text ?? ""])
    #expect(first.entries.first { $0.id == id }?.updatedAtMillis == second.entries.first { $0.id == id }?.updatedAtMillis)
    let plan = NovelFeed.plan(stored: Self.stored(before), storedRevision: before.revision, manifest: after)
    #expect(!plan.revisionChanged)
    #expect(plan.isUpToDate)
  }

  @Test func shouldLetTheFeedPointAtOnlyTheNovelsThatChanged() async throws {
    let first = try await Self.load("site-v1")
    let second = try await Self.load("site-v2")
    let followed = first.entries.map { FollowedNovel(id: $0.id, revision: $0.revision) }
    let checkedThrough = try #require(first.feed.newestMillis(publishedAt: first.index.updatedAtMillis))
    let decision = UpdatesCheck.changed(followed: followed, feed: second.feed, checkedThrough: checkedThrough, indexUpdatedAtMillis: second.index.updatedAtMillis)
    #expect(decision.feedCoversCheck)
    #expect(Set(decision.fetch.map(\.text)) == ["the-lantern-keeper", "tsukikage-no-tabiji"])
    #expect(decision.upToDate.map(\.text) == ["treatise-on-the-salt-markets"])
    #expect(decision.checkedThrough == second.index.updatedAtMillis)
  }
}
