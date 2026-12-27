import Foundation
import GRDB
import ShadowReading
import ShadowStore
import Testing

@testable import ReaderCore

extension CatalogMirror {
  fileprivate func search(_ query: CatalogQuery) async throws(CatalogError) -> [CatalogSearchHit] { try await page(query).hits }
}

@Suite("CatalogMirror", TestTimeLimit.standard)
struct CatalogMirrorTests {
  private typealias F = CatalogFixtures

  private static func mirror() throws -> (CatalogMirror, VaultStore) {
    let store = try ReaderStore.openInMemory(.main)
    return (CatalogMirror(store: store), store)
  }

  private static func catalog(_ server: CatalogServer, shards: [(String, [ShardEntry])], etag: String = "\"i1\"") throws -> [CatalogIndex.Shard] {
    var listed = [CatalogIndex.Shard]()
    for (path, entries) in shards {
      let (shard, data) = try F.shard(path, entries: entries)
      server.serve(path, data)
      listed.append(shard)
    }
    server.serve("index.json", try F.index(listed), etag: etag)
    return listed
  }

  @Test func shouldCreateNoTableUntilAWriteNeedsOne() async throws {
    let (mirror, store) = try Self.mirror()
    #expect(try await mirror.state(of: F.source) == .empty)
    #expect(try await mirror.search(CatalogQuery(text: "salt")).isEmpty)
    #expect(try await mirror.search(CatalogQuery()).isEmpty)
    #expect(try await store.read { try CatalogMirrorTables.sources(in: $0.database) }.isEmpty)
    #expect(try await store.read { transaction in try transaction.database.tableExists(CatalogMirrorTables.entry) } == false)
  }

  @Test func shouldMirrorACatalogAndFetchOnlyShardsWhoseHashChanged() async throws {
    let server = CatalogServer()
    let (mirror, _) = try Self.mirror()
    _ = try Self.catalog(
      server, shards: [("shards/0000.json", [try F.entry("a-1", title: "Salt & Static")]), ("shards/0001.json.zip", [try F.entry("b-1", title: "Lantern")])])
    let refresh = CatalogRefresh(client: try F.client(server), mirror: mirror)

    let first = try await refresh.run()
    #expect(first.indexChanged)
    #expect(first.fetchedShards.map(\.text) == ["shards/0000.json", "shards/0001.json.zip"])

    let unchanged = try await refresh.run()
    #expect(!unchanged.indexChanged)
    #expect(server.requests(to: "index.json").last?.value(forHTTPHeaderField: "If-None-Match") == "\"i1\"")

    _ = try Self.catalog(
      server, shards: [("shards/0000.json", [try F.entry("a-1", title: "Salt & Static")]), ("shards/0001.json.zip", [try F.entry("b-2", title: "Ember")])],
      etag: "\"i2\"")
    let before = server.requests(to: "shards/0000.json").count
    let second = try await refresh.run()
    #expect(second.fetchedShards.map(\.text) == ["shards/0001.json.zip"])
    #expect(second.skippedShards == 1)
    #expect(server.requests(to: "shards/0000.json").count == before)
    #expect(try await mirror.search(CatalogQuery(text: "Lantern")).isEmpty)
    #expect(try await mirror.search(CatalogQuery(text: "Ember")).map(\.entry.id.text) == ["b-2"])
    #expect(try await mirror.search(CatalogQuery(text: "Static")).map(\.entry.id.text) == ["a-1"])
  }

  @Test func shouldReplaceOnlyTheRowsOfTheShardItReplaces() async throws {
    let (mirror, _) = try Self.mirror()
    let (first, _) = try F.shard("shards/0000.json", entries: [])
    let (second, _) = try F.shard("shards/0001.json", entries: [])
    try await mirror.replaceShard(first, with: [try F.entry("a-1", title: "Alpha Tide"), try F.entry("a-2", title: "Alpha Reef")], source: F.source)
    try await mirror.replaceShard(second, with: [try F.entry("b-1", title: "Beta Tide")], source: F.source)
    try await mirror.replaceShard(first, with: [try F.entry("a-3", title: "Alpha Shoal")], source: F.source)
    let ids = Set(try await mirror.search(CatalogQuery()).map(\.entry.id.text))
    #expect(ids == ["a-3", "b-1"])
    #expect(try await mirror.search(CatalogQuery(text: "Tide")).map(\.entry.id.text) == ["b-1"])
    #expect(try await mirror.state(of: F.source).shards.keys.map(\.text).sorted() == ["shards/0000.json", "shards/0001.json"])
  }

  @Test func shouldDropShardsTheIndexNoLongerListsAndKeepAnInterruptedRefreshResumable() async throws {
    let server = CatalogServer()
    let (mirror, _) = try Self.mirror()
    _ = try Self.catalog(server, shards: [("shards/0000.json", [try F.entry("a-1", title: "Alpha")]), ("shards/0001.json", [try F.entry("b-1", title: "Beta")])])
    let refresh = CatalogRefresh(client: try F.client(server), mirror: mirror)
    _ = try await refresh.run()

    let listed = try Self.catalog(
      server, shards: [("shards/0002.json", [try F.entry("c-1", title: "Gamma")]), ("shards/0003.json", [try F.entry("d-1", title: "Delta")])], etag: "\"i2\"")
    server.serve(raw: "catalog.example.org/library/shards/0003.json", .init(status: 503))
    await #expect(throws: CatalogError.self) { try await refresh.run() }
    let interrupted = try await mirror.state(of: F.source)
    #expect(interrupted.indexValidator?.etag == "\"i1\"")
    #expect(interrupted.shards[listed[0].path] == listed[0].sha256)

    _ = try Self.catalog(
      server, shards: [("shards/0002.json", [try F.entry("c-1", title: "Gamma")]), ("shards/0003.json", [try F.entry("d-1", title: "Delta")])], etag: "\"i2\"")
    let resumed = try await refresh.run()
    #expect(resumed.fetchedShards.map(\.text) == ["shards/0003.json"])
    #expect(resumed.droppedShards.map(\.text) == ["shards/0000.json", "shards/0001.json"])
    #expect(Set(try await mirror.search(CatalogQuery()).map(\.entry.id.text)) == ["c-1", "d-1"])
    #expect(try await mirror.state(of: F.source).indexValidator?.etag == "\"i2\"")
  }

  @Test func shouldSearchByTrigramAcrossTitleAuthorTagsAndDescriptionRankingTitleFirst() async throws {
    let (mirror, _) = try Self.mirror()
    let (shard, _) = try F.shard("shards/0000.json", entries: [])
    try await mirror.replaceShard(
      shard,
      with: [
        try F.entry("d-1", title: "Quiet Harbor", description: "A lighthouse story told backwards."),
        try F.entry("t-1", title: "The Lighthouse Keeper", author: "Mara Quell"),
        try F.entry("a-1", title: "Tidewater", author: "Lighthousey Smith"),
        try F.entry("g-1", title: "Gears", tags: ["Steampunk"]),
      ], source: F.source)
    let hits = try await mirror.search(CatalogQuery(text: "lighthouse"))
    #expect(hits.first?.entry.id.text == "t-1")
    #expect(Set(hits.map(\.entry.id.text)) == ["t-1", "a-1", "d-1"])
    #expect(try await mirror.search(CatalogQuery(text: "ghthou")).count == 3)
    #expect(try await mirror.search(CatalogQuery(text: "steampunk")).map(\.entry.id.text) == ["g-1"])
    #expect(try await mirror.search(CatalogQuery(text: "lighthouse quell")).map(\.entry.id.text) == ["t-1"])
    #expect(try await mirror.search(CatalogQuery(text: "\"lighthouse\" OR gears*")).isEmpty)
    #expect(try await mirror.search(CatalogQuery(text: "   ")).count == 4)
  }

  @Test func shouldMatchCJKTitlesIncludingTwoCharacterTerms() async throws {
    let (mirror, _) = try Self.mirror()
    let (shard, _) = try F.shard("shards/0000.json", entries: [])
    try await mirror.replaceShard(
      shard,
      with: [
        try F.entry("j-1", title: "東京の夜明け", author: "山田太郎", language: "ja"),
        try F.entry("z-1", title: "长安十二时辰", author: "马伯庸", language: "zh-Hans"),
        try F.entry("k-1", title: "서울의 봄", language: "ko"),
      ], source: F.source)
    #expect(try await mirror.search(CatalogQuery(text: "東京の")).map(\.entry.id.text) == ["j-1"])
    #expect(try await mirror.search(CatalogQuery(text: "東京")).map(\.entry.id.text) == ["j-1"])
    #expect(try await mirror.search(CatalogQuery(text: "长安")).map(\.entry.id.text) == ["z-1"])
    #expect(try await mirror.search(CatalogQuery(text: "马伯庸")).map(\.entry.id.text) == ["z-1"])
    #expect(try await mirror.search(CatalogQuery(text: "서울")).map(\.entry.id.text) == ["k-1"])
    #expect(try await mirror.search(CatalogQuery(text: "十二", language: "zh")).map(\.entry.id.text) == ["z-1"])
    #expect(try await mirror.search(CatalogQuery(text: "十二", language: "ja")).isEmpty)
  }

  @Test func shouldIgnoreCaseAndDiacritics() async throws {
    let (mirror, _) = try Self.mirror()
    let (shard, _) = try F.shard("shards/0000.json", entries: [])
    let decomposed = "Cafe\u{301} Ele\u{301}gie"
    try await mirror.replaceShard(
      shard, with: [try F.entry("c-1", title: "Café Noir", author: "Zoë Brontë"), try F.entry("e-1", title: decomposed)], source: F.source)
    #expect(try await mirror.search(CatalogQuery(text: "cafe noir")).map(\.entry.id.text) == ["c-1"])
    #expect(try await mirror.search(CatalogQuery(text: "CAFÉ")).map(\.entry.id.text).sorted() == ["c-1", "e-1"])
    #expect(try await mirror.search(CatalogQuery(text: "bronte")).map(\.entry.id.text) == ["c-1"])
    #expect(try await mirror.search(CatalogQuery(text: "élégie")).map(\.entry.id.text) == ["e-1"])
    #expect(try await mirror.search(CatalogQuery(text: "zo")).map(\.entry.id.text) == ["c-1"])
  }

  @Test func shouldFilterBySourceTagLanguageAndUpdateTime() async throws {
    let (mirror, _) = try Self.mirror()
    let other = ReaderStoreFixture.uuid("0190f3a0-0000-7000-8000-0000000000f2")
    let (shard, _) = try F.shard("shards/0000.json", entries: [])
    try await mirror.replaceShard(
      shard,
      with: [
        try F.entry("s-1", title: "Star Sea", tags: ["Sci-Fi"], language: "en-GB", updatedAtMillis: 3_000),
        try F.entry("s-2", title: "Star Fog", tags: ["fantasy"], language: "de", updatedAtMillis: 1_000),
      ], source: F.source)
    try await mirror.replaceShard(shard, with: [try F.entry("s-3", title: "Star Sky", tags: ["sci-fi"], updatedAtMillis: 2_000)], source: other)
    #expect(try await mirror.search(CatalogQuery(text: "star")).map(\.entry.id.text) == ["s-1", "s-3", "s-2"])
    #expect(try await mirror.search(CatalogQuery(text: "star", source: other)).map(\.entry.id.text) == ["s-3"])
    #expect(try await mirror.search(CatalogQuery(text: "star", tags: ["SCI-FI"])).map(\.entry.id.text) == ["s-1", "s-3"])
    #expect(try await mirror.search(CatalogQuery(text: "star", language: "en")).map(\.entry.id.text) == ["s-1", "s-3"])
    #expect(try await mirror.search(CatalogQuery(text: "star", updatedSinceMillis: 2_000)).map(\.entry.id.text) == ["s-1", "s-3"])
    #expect(try await mirror.search(CatalogQuery(tags: ["fantasy"])).map(\.entry.id.text) == ["s-2"])
    #expect(try await mirror.search(CatalogQuery(limit: 2)).map(\.entry.id.text) == ["s-1", "s-3"])
    #expect(try await mirror.search(CatalogQuery(source: F.source, tags: ["sci-fi"])).map(\.entry.id.text) == ["s-1"])
    #expect(try await mirror.facets().tags.first == CatalogLabelCount(label: "sci-fi", count: 2))
    #expect(try await mirror.entry(try ReaderStoreFixture.novel("s-3"), source: other)?.title == "Star Sky")
  }

  @Test func shouldFilterByGenreStatusKindAndLength() async throws {
    let (mirror, _) = try Self.mirror()
    let (shard, _) = try F.shard("shards/0000.json", entries: [])
    try await mirror.replaceShard(
      shard,
      with: [
        try F.entry("a", title: "Alpha", genres: [.fantasy, .mystery], tags: ["cozy", "slow burn"], status: .completed, chapters: 12),
        try F.entry("b", title: "Beta", genres: [.fantasy], tags: ["cozy"], status: .ongoing, kind: .comic, chapters: 80),
        try F.entry("c", title: "Fantasy Gamma", status: nil, chapters: 300),
      ], source: F.source)
    func ids(_ query: CatalogQuery) async throws -> [String] { try await mirror.search(query).map(\.entry.id.text).sorted() }
    #expect(try await ids(CatalogQuery(genres: [.fantasy])) == ["a", "b"])
    #expect(try await ids(CatalogQuery(genres: [.fantasy, .mystery])) == ["a"])
    #expect(try await ids(CatalogQuery(genres: [.sliceOfLife])).isEmpty)
    #expect(try await ids(CatalogQuery(tags: ["cozy", "slow burn"])) == ["a"])
    #expect(try await ids(CatalogQuery(status: .completed)) == ["a"])
    #expect(try await ids(CatalogQuery(kind: .comic)) == ["b"])
    #expect(try await ids(CatalogQuery(minimumChapters: 50, maximumChapters: 200)) == ["b"])
    #expect(try await ids(CatalogQuery(text: "fantasy")) == ["a", "b", "c"])
    #expect(try await ids(CatalogQuery(text: "fantasy", genres: [.fantasy], status: .ongoing)) == ["b"])
    #expect(try await mirror.search(CatalogQuery(text: "fantasy")).first?.entry.id.text == "c")
    let facets = try await mirror.facets(source: F.source)
    #expect(facets.genres == [CatalogLabelCount(label: "Fantasy", count: 2), CatalogLabelCount(label: "Mystery", count: 1)])
    #expect(facets.languages == ["en"])
  }

  @Test func shouldSortAndPageWithoutRepeatingANovelTwoShardsList() async throws {
    let (mirror, _) = try Self.mirror()
    let (first, _) = try F.shard("shards/0000.json", entries: [])
    let (second, _) = try F.shard("shards/0001.json", entries: [])
    try await mirror.replaceShard(
      first,
      with: [
        try F.entry("d", title: "delta", chapters: 4, words: 10, updatedAtMillis: 1), try F.entry("a", title: "Álpha", chapters: 1, updatedAtMillis: 4),
        try F.entry("c", title: "Charlie", chapters: 9, words: 30, updatedAtMillis: 2),
      ], source: F.source)
    try await mirror.replaceShard(
      second, with: [try F.entry("a", title: "Álpha", chapters: 1, updatedAtMillis: 4), try F.entry("b", title: "bravo", chapters: 7, words: 20)], source: F.source)

    var (seen, offset) = ([String](), Int?.some(0))
    while let start = offset {
      let page = try await mirror.page(CatalogQuery(sort: .title, offset: start, limit: 2))
      #expect(page.total == 4)
      seen += page.hits.map(\.entry.id.text)
      offset = page.nextOffset
    }
    #expect(seen == ["a", "b", "c", "d"])
    #expect(try await mirror.page(CatalogQuery(sort: .chapters)).hits.map(\.entry.id.text) == ["c", "b", "d", "a"])
    #expect(try await mirror.page(CatalogQuery(sort: .words)).hits.map(\.entry.id.text) == ["c", "b", "d", "a"])
    #expect(try await mirror.page(CatalogQuery(sort: .updated)).hits.map(\.entry.id.text) == ["a", "c", "d", "b"])
  }

  @Test func shouldLookUpANovelsOtherShardsByTheNovel() async throws {
    let (mirror, store) = try Self.mirror()
    let (shard, _) = try F.shard("shards/0000.json", entries: [])
    try await mirror.replaceShard(shard, with: [try F.entry("a", title: "Alpha")], source: F.source)
    let plan = try await store.read { transaction in
      try Row.fetchAll(transaction.database, sql: "EXPLAIN QUERY PLAN SELECT COUNT(*) FROM rd_local_catalog_entry e WHERE \(CatalogSearchPlan.firstListing)")
        .map { $0["detail"] as String }
    }
    #expect(plan.contains { $0.contains("rd_local_catalog_entry_novel (source=? AND novel=? AND shard<?)") }, "\(plan)")
  }

  @Test func shouldMirrorEverythingAgainWhenTheTablesPredateGenres() async throws {
    let server = CatalogServer()
    let (mirror, store) = try Self.mirror()
    _ = try Self.catalog(server, shards: [("shards/0000.json", [try F.entry("a-1", title: "Alpha", genres: [.fantasy])])])
    let refresh = CatalogRefresh(client: try F.client(server), mirror: mirror)
    _ = try await refresh.run()
    try await store.write { transaction in
      try transaction.database.execute(sql: "ALTER TABLE rd_local_catalog_entry DROP COLUMN genre_list")
    }
    #expect(try await mirror.state(of: F.source) == .empty)
    #expect(try await mirror.page(CatalogQuery()) == .empty)
    #expect(try await mirror.facets() == .empty)

    #expect(try await refresh.run().fetchedShards.map(\.text) == ["shards/0000.json"])
    #expect(try await mirror.search(CatalogQuery(genres: [.fantasy])).map(\.entry.id.text) == ["a-1"])
  }

  @Test func shouldForgetEverythingMirroredForARemovedSourceOnly() async throws {
    let server = CatalogServer()
    let (mirror, store) = try Self.mirror()
    _ = try Self.catalog(server, shards: [("shards/0000.json", [try F.entry("a-1", title: "Alpha Tide")])])
    server.serve("updates.json", try ReaderStoreFixture.fixture("catalog-contract/updates-v1.json"), etag: "\"u1\"")
    let refresh = CatalogRefresh(client: try F.client(server), mirror: mirror)
    _ = try await refresh.run()
    _ = try await refresh.updates()
    let manifest = try NovelManifest.decode(try ReaderStoreFixture.fixture("catalog-contract/novel-v1.json"))
    try await mirror.saveManifest(manifest, validator: nil, source: F.source)
    let other = ReaderStoreFixture.uuid("0190f3a0-0000-7000-8000-0000000000f2")
    let (shard, _) = try F.shard("shards/0000.json", entries: [])
    try await mirror.replaceShard(shard, with: [try F.entry("b-1", title: "Beta Tide")], source: other)

    try await mirror.forget(source: F.source)
    #expect(try await mirror.state(of: F.source) == .empty)
    #expect(try await mirror.manifest(of: manifest.id, source: F.source) == nil)
    #expect(try await mirror.search(CatalogQuery(text: "tide")).map(\.entry.id.text) == ["b-1"])
    let ftsRows = try await store.read { transaction in
      try Int.fetchOne(transaction.database, sql: "SELECT COUNT(*) FROM rd_local_catalog_entry_fts WHERE rd_local_catalog_entry_fts MATCH '\"alpha\"'")
    }
    #expect(ftsRows == 0)

    try await mirror.forgetSources(keeping: [])
    #expect(try await mirror.search(CatalogQuery(text: "tide")).isEmpty)
    #expect(try await store.read { try CatalogMirrorTables.sources(in: $0.database) }.isEmpty)
  }

  @Test func shouldForgetInsideTheWriteThatRemovesTheSource() async throws {
    let (mirror, store) = try Self.mirror()
    let (shard, _) = try F.shard("shards/0000.json", entries: [])
    try await mirror.replaceShard(shard, with: [try F.entry("a-1", title: "Alpha")], source: F.source)
    try await store.write { transaction in try CatalogMirror.forget(source: F.source, in: transaction.database) }
    #expect(try await mirror.search(CatalogQuery()).isEmpty)
  }

  @Test func shouldReplayTheCachedFeedAndManifestOnNotModified() async throws {
    let server = CatalogServer()
    let (mirror, _) = try Self.mirror()
    _ = try Self.catalog(server, shards: [])
    server.serve("updates.json", try ReaderStoreFixture.fixture("catalog-contract/updates-v1.json"), etag: "\"u1\"")
    server.serve("novels/3f1c/novel.json", try ReaderStoreFixture.fixture("catalog-contract/novel-v1.json"), etag: "\"m1\"")
    let refresh = CatalogRefresh(client: try F.client(server), mirror: mirror)
    _ = try await refresh.run()
    let feed = try await refresh.updates()
    #expect(try await refresh.updates() == feed)
    #expect(server.requests(to: "updates.json").last?.value(forHTTPHeaderField: "If-None-Match") == "\"u1\"")

    let novel = try ReaderStoreFixture.novel()
    let path = try F.path("novels/3f1c/novel.json")
    let manifest = try await refresh.manifest(of: novel, at: path)
    #expect(try await refresh.manifest(of: novel, at: path) == manifest)
    #expect(server.requests(to: "novels/3f1c/novel.json").map { $0.value(forHTTPHeaderField: "If-None-Match") } == [nil, "\"m1\""])
  }

  @Test func shouldKeepTheSearchIndexEqualToItsRowsWhenAShardListsANovelTwice() async throws {
    let (mirror, store) = try Self.mirror()
    let (shard, _) = try F.shard("shards/0000.json", entries: [])
    let entries = [try F.entry("n-1", title: "Harbor Lights"), try F.entry("n-1", title: "Harbor Lamps"), try F.entry("n-2", title: "Harbor Fog")]
    try await mirror.replaceShard(shard, with: entries, source: F.source)
    try await mirror.replaceShard(shard, with: entries.reversed(), source: F.source)
    try await store.write { transaction in
      try transaction.database.execute(sql: "INSERT INTO rd_local_catalog_entry_fts(rd_local_catalog_entry_fts) VALUES('integrity-check')")
    }
    #expect(try await mirror.search(CatalogQuery(text: "harbor")).map(\.entry.title).sorted() == ["Harbor Fog", "Harbor Lamps"])
    #expect(try await mirror.search(CatalogQuery(text: "lights")).isEmpty)
  }

  @Test func shouldRepairTheMirrorAgainstTheCachedIndexWhenItIsNotModified() async throws {
    let server = CatalogServer()
    let (mirror, store) = try Self.mirror()
    _ = try Self.catalog(server, shards: [("shards/0000.json", [try F.entry("a-1", title: "Alpha")]), ("shards/0001.json", [try F.entry("b-1", title: "Beta")])])
    let refresh = CatalogRefresh(client: try F.client(server), mirror: mirror)
    _ = try await refresh.run()
    try await store.write { transaction in
      for table in ["rd_local_catalog_entry", "rd_local_catalog_shard"] {
        let column = table == "rd_local_catalog_shard" ? "path" : "shard"
        try transaction.database.execute(sql: "DELETE FROM \(table) WHERE \(column) = 'shards/0001.json'")
      }
      try transaction.database.execute(
        sql: "INSERT INTO rd_local_catalog_shard (source, path, sha256) VALUES (?, 'shards/0009.json', ?)", arguments: [F.source, String(repeating: "f", count: 64)])
    }
    let repaired = try await refresh.run()
    #expect(!repaired.indexChanged)
    #expect(repaired.fetchedShards.map(\.text) == ["shards/0001.json"])
    #expect(repaired.droppedShards.map(\.text) == ["shards/0009.json"])
    #expect(Set(try await mirror.search(CatalogQuery()).map(\.entry.id.text)) == ["a-1", "b-1"])
    #expect(try await mirror.state(of: F.source).shards.keys.map(\.text).sorted() == ["shards/0000.json", "shards/0001.json"])
    #expect(try await refresh.run().fetchedShards.isEmpty)
  }
}
