import Foundation
import ShadowReading
import Testing

@testable import ReaderCore

@Suite("Catalog contract v1", TestTimeLimit.quick)
struct CatalogContractTests {
  private typealias F = CatalogFixtures

  @Test func shouldDecodeTheFrozenV1Index() throws {
    let index = try CatalogIndex.decode(try ReaderStoreFixture.fixture("catalog-contract/index-v1.json"))
    #expect(index.version == 1)
    #expect(index.name == "Public Repository")
    #expect(index.contact == "reports@example.org")
    #expect(index.updatedAtMillis == 1_796_544_000_000)
    #expect(index.count == 1_204)
    #expect(index.shards.map(\.path.text) == ["shards/0000.json.zip", "shards/0001.json"])
    #expect(index.shards.map(\.count) == [400, 804])
    #expect(index.shards.first?.bytes == 612_345)
    #expect(index.shards.first?.sha256.hex == "4f0c3a5e9d2b7c18e6a1f0d39b8c2e7a5d4f1b0c9e8a7d6c5b4a3f2e1d0c9b8a")
    #expect(index.updates?.text == "updates.json")
    #expect(index.capabilities.search == nil)
  }

  @Test func shouldDecodeTheFrozenV1UpdatesFeed() throws {
    let feed = try UpdatesFeed.decode(try ReaderStoreFixture.fixture("catalog-contract/updates-v1.json"))
    #expect(feed.changes.map(\.id.text) == ["salt-and-static-3f1c", "the-lantern-keeper-a2d4"])
    #expect(feed.changes.map(\.revision) == ["9c1e5b2a", "77ab01fe"])
    #expect(feed.changes.map(\.chapters) == [48, 12])
    #expect(feed.changes.map(\.atMillis) == [1_796_543_880_000, 1_796_505_249_250])
  }

  @Test func shouldDecodeTheFrozenV1ShardEntry() throws {
    let data = try ReaderStoreFixture.fixture("catalog-contract/shard-v1.json")
    let shard = CatalogIndex.Shard(path: try F.path("shards/0000.json"), count: 1, bytes: data.count, sha256: try F.digest(of: data))
    let decoded = try CatalogShard.decode(data, as: shard)
    let entry = try #require(decoded.entries.first)
    #expect(decoded.skipped == 0)
    #expect(entry.id.text == "salt-and-static-3f1c")
    #expect(entry.revision == "9c1e5b2a")
    #expect(entry.status == .ongoing)
    #expect(entry.title == "Salt & Static")
    #expect(entry.author == "Ines Okafor")
    #expect(entry.language == "en")
    #expect(entry.kind == .text)
    #expect(entry.tags == ["sci-fi"])
    #expect(entry.description == "A lighthouse keeper hears the sea broadcasting.")
    #expect(entry.chapters == 38)
    #expect(entry.plannedChapters == 60)
    #expect(entry.words == 91_000)
    #expect(entry.updatedAtMillis == 1_796_543_880_000)
    #expect(entry.cover?.text == "covers/3f1c.jpg")
    #expect(entry.novel.text == "novels/3f1c/novel.json")
  }

  @Test func shouldDecodeTheFrozenV1ShardEntryWithGenres() throws {
    let data = try ReaderStoreFixture.fixture("catalog-contract/shard-v1-genres.json")
    let entry = try #require(try CatalogShard.decode(data, as: try Self.shard(for: data)).entries.first)
    #expect(entry.genres == [.sciFi, .mystery])
    #expect(entry.tags == ["sci-fi"])
    let written = try F.json([entry])
    #expect(try CatalogShard.decode(written, as: try Self.shard(for: written)).entries == [entry])
  }

  @Test func shouldKnowExactlyTheFrozenGenresAndDropAnyOther() throws {
    let frozen = try JSONDecoder().decode([String].self, from: try ReaderStoreFixture.fixture("catalog-contract/genres-v1.json"))
    #expect(NovelGenre.allCases.map(\.rawValue) == frozen)
    let data = Data(#"[{"id":"a","revision":"r","title":"T","chapters":1,"novel":"n.json","genres":["Gothic","Horror"]}]"#.utf8)
    #expect(try CatalogShard.decode(data, as: try Self.shard(for: data)).entries.first?.genres == [.horror])
  }

  @Test func shouldReadAnEntryWithoutGenresAsHavingNoneAndSkipOneWithTooMany() throws {
    let member = #""revision":"r","title":"T","chapters":1,"novel":"n.json""#
    let many = (0...CatalogLimits.genres).map { "\"g\($0)\"" }.joined(separator: ",")
    let data = Data(#"[{"id":"a",\#(member)},{"id":"b",\#(member),"genres":[\#(many)]},{"id":"c",\#(member),"genres":[""]}]"#.utf8)
    let shard = try CatalogShard.decode(data, as: CatalogIndex.Shard(path: try F.path("s.json"), count: 3, bytes: data.count, sha256: try F.digest(of: data)))
    #expect(shard.entries.map(\.id.text) == ["a"])
    #expect(shard.entries.first?.genres.isEmpty == true)
    #expect(shard.skipped == 2)
  }

  @Test func shouldDecodeTheFrozenV1NovelManifest() throws {
    let manifest = try NovelManifest.decode(try ReaderStoreFixture.fixture("catalog-contract/novel-v1.json"), expecting: try ReaderStoreFixture.novel())
    #expect(manifest.revision == "9c1e5b2a")
    #expect(manifest.status == .ongoing)
    #expect(manifest.bundle?.path.text == "novels/3f1c/3f1c.9c1e.novel")
    #expect(manifest.bundle?.bytes == 14_890_000)
    let chapter = try #require(manifest.chapters.first)
    #expect(chapter.id.text == "c-9f2a")
    #expect(chapter.number == 43)
    #expect(chapter.title == "The Salt Road")
    #expect(chapter.words == 2_910)
    #expect(chapter.bytes == 5_120)
    #expect(chapter.path.text == "novels/3f1c/chapters/c-9f2a.3b7e1a90.md")
    let image = try #require(manifest.images.first)
    #expect(image.role == .scene)
    #expect(image.chapter?.text == "c-9f2a")
    #expect(image.bytes == nil)
  }

  @Test func shouldReadBackWhatItWritesForEveryDocument() throws {
    let index = try CatalogIndex.decode(try ReaderStoreFixture.fixture("catalog-contract/index-v1.json"))
    #expect(try CatalogIndex.decode(try F.json(index)) == index)
    let manifest = try NovelManifest.decode(try ReaderStoreFixture.fixture("catalog-contract/novel-v1.json"))
    #expect(try NovelManifest.decode(try F.json(manifest)) == manifest)
    let feed = try UpdatesFeed.decode(try ReaderStoreFixture.fixture("catalog-contract/updates-v1.json"))
    #expect(try UpdatesFeed.decode(try F.json(feed)) == feed)
  }

  @Test func shouldIgnoreUnknownMembers() throws {
    let index = """
      {"format":"com.shadow.apps.reader.catalog","version":1,"name":"N","contact":"c@example.org","updatedAt":"2026-12-06T08:00:00Z","count":0,
       "shards":[],"mirrors":["x"],"capabilities":{"search":{"url":"q"},"translate":true},"future":{"a":1}}
      """
    let decoded = try CatalogIndex.decode(Data(index.utf8))
    #expect(decoded.shards.isEmpty)
    #expect(decoded.updates == nil)
    #expect(decoded.capabilities.search == nil)
    let manifest = """
      {"id":"n-1","revision":"r","chapters":[{"id":"c","number":1,"title":"T","words":1,"sha256":"\(String(repeating: "A", count: 64))","bytes":1,
       "path":"c.md","audio":"c.mp3"}],"narrator":"x"}
      """
    let novel = try NovelManifest.decode(Data(manifest.utf8))
    #expect(novel.chapters.first?.sha256.hex == String(repeating: "a", count: 64))
    #expect(novel.status == nil)
  }

  @Test func shouldKeepAnUnknownStatusKindAndRole() throws {
    let entry = """
      [{"id":"n","revision":"r","title":"T","chapters":1,"novel":"n.json","status":"abandoned","kind":"audio"}]
      """
    let data = Data(entry.utf8)
    let shard = CatalogIndex.Shard(path: try F.path("s.json"), count: 1, bytes: data.count, sha256: try F.digest(of: data))
    let decoded = try #require(try CatalogShard.decode(data, as: shard).entries.first)
    #expect(decoded.status == .unknown("abandoned"))
    #expect(decoded.kind == .unknown("audio"))
    #expect(try CatalogShard.decode(try F.json([decoded]), as: try Self.shard(for: try F.json([decoded]))).entries == [decoded])
  }

  @Test func shouldRefuseAnotherFormatByName() {
    let data = Data(#"{"format":"com.shadow.apps.novelforge.reading","version":1}"#.utf8)
    #expect(throws: CatalogError.self) { try CatalogIndex.decode(data) }
    #expect(Self.code { try CatalogIndex.decode(data) } == "catalog.wrong_format")
    #expect(Self.code { try CatalogIndex.decode(Data("{}".utf8)) } == "catalog.wrong_format")
  }

  @Test func shouldRefuseANewerVersionBeforeJudgingItsMembers() {
    let data = Data(#"{"format":"com.shadow.apps.reader.catalog","version":2,"shards":"changed meaning"}"#.utf8)
    #expect(Self.code { try CatalogIndex.decode(data) } == "catalog.unsupported_version")
    guard case .unsupportedVersion(2) = Self.error({ try CatalogIndex.decode(data) }) else {
      Issue.record("a newer version is refused as unsupported")
      return
    }
  }

  @Test func shouldRefuseMalformedDocuments() {
    let cases = [
      "not json",
      "[]",
      #"{"format":"com.shadow.apps.reader.catalog","version":1}"#,
      #"{"format":"com.shadow.apps.reader.catalog","version":0,"name":"N","contact":"c","updatedAt":"2026-12-06T08:00:00Z","count":0,"shards":[]}"#,
      #"{"format":"com.shadow.apps.reader.catalog","version":1,"name":"N","contact":"c","updatedAt":"yesterday","count":0,"shards":[]}"#,
      #"{"format":"com.shadow.apps.reader.catalog","version":1,"name":"","contact":"c","updatedAt":"2026-12-06T08:00:00Z","count":0,"shards":[]}"#,
      #"{"format":"com.shadow.apps.reader.catalog","version":1,"name":"N","contact":"c","updatedAt":"2026-12-06T08:00:00Z","count":-1,"shards":[]}"#,
    ]
    for text in cases { #expect(Self.code { try CatalogIndex.decode(Data(text.utf8)) } == "catalog.malformed", "\(text)") }
    #expect(Self.code { try NovelManifest.decode(Data(#"{"id":"n","revision":"r","chapters":[{"id":"c","number":1}]}"#.utf8)) } == "catalog.malformed")
  }

  @Test func shouldRefuseAManifestThatListsAChapterTwiceOrAnswersForAnotherNovel() throws {
    let chapter = #"{"id":"c","number":1,"title":"T","words":1,"sha256":"\#(String(repeating: "b", count: 64))","bytes":1,"path":"c.md"}"#
    let twice = Data(#"{"id":"n","revision":"r","chapters":[\#(chapter),\#(chapter)]}"#.utf8)
    #expect(Self.code { try NovelManifest.decode(twice) } == "catalog.malformed")
    let other = Data(#"{"id":"other","revision":"r","chapters":[\#(chapter)]}"#.utf8)
    #expect(Self.code { try NovelManifest.decode(other, expecting: try ReaderStoreFixture.novel("n")) } == "catalog.identity_mismatch")
  }

  @Test func shouldRefuseUnsafePaths() throws {
    let unsafe = [
      "", "/etc/passwd", "../index.json", "a/../../b", "a/./b", "a//b", "https://evil.example/x.json", "//evil.example/x", "a\\b", "a%2e%2e/b", "a?b=1",
      "a#frag", "a b", "ä.json", "javascript:alert(1)", String(repeating: "a", count: CatalogLimits.pathBytes + 1),
    ]
    for text in unsafe { #expect(CatalogPath(text) == nil, "\(text)") }
    for text in ["index.json", "shards/0000.json.zip", "novels/3f1c/chapters/c-9f2a.3b7e1a90.md", "a~b_c.d-e"] { #expect(CatalogPath(text) != nil, "\(text)") }
    let index = Data(
      #"{"format":"com.shadow.apps.reader.catalog","version":1,"name":"N","contact":"c","updatedAt":"2026-12-06T08:00:00Z","count":0,"shards":[],"updates":"../u.json"}"#
        .utf8)
    #expect(Self.code { try CatalogIndex.decode(index) } == "catalog.unsafe_path")
  }

  @Test func shouldResolveEveryPathUnderTheSourceOnItsOrigin() throws {
    let origin = try CatalogOrigin(try F.sourceURL("https://Catalog.Example.org/library/index.json"))
    #expect(origin.base.absoluteString == "https://Catalog.Example.org/library/")
    let resolved = origin.resolve(try F.path("novels/3f1c/novel.json"))
    #expect(resolved.absoluteString == "https://Catalog.Example.org/library/novels/3f1c/novel.json")
    #expect(origin.contains(resolved))
    #expect(!origin.contains(try #require(URL(string: "https://catalog.example.org:8443/library/x"))))
    #expect(!origin.contains(try #require(URL(string: "http://catalog.example.org/library/x"))))
    #expect(!origin.contains(try #require(URL(string: "https://evil.example/library/x"))))
    #expect(try CatalogOrigin(try F.sourceURL("https://example.org")).base.absoluteString == "https://example.org/")
  }

  @Test func shouldRequireHTTPSExceptOnThisMachine() throws {
    #expect(Self.code { try CatalogOrigin(try F.sourceURL("http://catalog.example.org/")) } == "catalog.insecure_source")
    #expect(throws: Never.self) { _ = try CatalogOrigin(try F.sourceURL("http://localhost:8080/catalog")) }
    #expect(throws: Never.self) { _ = try CatalogOrigin(try F.sourceURL("http://127.0.0.1:8080/catalog")) }
  }

  @Test func shouldSkipUnreadableShardEntriesAndCountThem() throws {
    let text = """
      [{"id":"good","revision":"r","title":"Good","chapters":1,"novel":"good.json"},
       {"id":"bad","revision":"r","title":"Bad","chapters":1,"novel":"../escape.json"},
       {"id":"","revision":"r","title":"No id","chapters":1,"novel":"x.json"}, 7]
      """
    let data = Data(text.utf8)
    let decoded = try CatalogShard.decode(data, as: try Self.shard(for: data))
    #expect(decoded.entries.map(\.id.text) == ["good"])
    #expect(decoded.skipped == 3)
  }

  @Test func shouldReadAZippedShardOnlyAsItsOneJSONMember() throws {
    let entries = [try F.entry("n-1", title: "One")]
    let (shard, data) = try F.shard("shards/0000.json.zip", entries: entries)
    #expect(try CatalogShard.decode(data, as: shard).entries == entries)
    let wrongMember = F.storedZip(name: "shard.txt", contents: try F.json(entries))
    let wrongShard = CatalogIndex.Shard(path: shard.path, count: 1, bytes: wrongMember.count, sha256: try F.digest(of: wrongMember))
    #expect(Self.code { try CatalogShard.decode(wrongMember, as: wrongShard) } == "catalog.malformed")
  }

  @Test func shouldRefuseAShardWhoseBytesOrHashDifferFromTheIndex() throws {
    let (shard, data) = try F.shard("shards/0000.json", entries: [try F.entry("n-1", title: "One")])
    #expect(Self.code { try CatalogShard.decode(data + Data(" ".utf8), as: shard) } == "catalog.size_mismatch")
    var tampered = data
    tampered[tampered.startIndex] = UInt8(ascii: " ")
    #expect(Self.code { try CatalogShard.decode(tampered, as: shard) } == "catalog.hash_mismatch")
  }

  @Test func shouldBoundDocumentSizesAndCounts() throws {
    let huge = Data(count: CatalogLimits.indexBytes + 1)
    #expect(Self.code { try CatalogIndex.decode(huge) } == "catalog.too_large")
    let change = #"{"id":"n","revision":"r","chapters":1,"at":"2026-12-06T08:00:00Z"}"#
    let tooMany = Data(("[" + Array(repeating: change, count: CatalogLimits.updates + 1).joined(separator: ",") + "]").utf8)
    #expect(Self.code { try UpdatesFeed.decode(tooMany) } == "catalog.malformed")
    let bigChapter =
      #"{"id":"n","revision":"r","chapters":[{"id":"c","number":1,"sha256":"\#(String(repeating: "c", count: 64))","bytes":\#(CatalogLimits.chapterBytes + 1),"path":"c.md"}]}"#
    #expect(Self.code { try NovelManifest.decode(Data(bigChapter.utf8)) } == "catalog.malformed")
  }

  @Test func shouldOnlyAcceptBearerTokenCharacters() {
    #expect(CatalogToken.isValid("abc.DEF-123_~+/=="))
    for token in ["", "a b", "a\r\nX-Evil: 1", "=abc", "ab=c", "tökén", String(repeating: "a", count: CatalogLimits.tokenBytes + 1)] {
      #expect(!CatalogToken.isValid(token), "\(token)")
    }
  }

  private static func indexText(count: Int, shards: [(String, Int, Int)]) -> Data {
    let listed = shards.map { path, count, bytes in #"{"path":"\#(path)","count":\#(count),"bytes":\#(bytes),"sha256":"\#(String(repeating: "a", count: 64))"}"# }
    let text =
      Self.indexHead + #""count":\#(count),"shards":[\#(listed.joined(separator: ","))]}"#
    return Data(text.utf8)
  }

  @Test func shouldRefuseAnIndexWhoseTotalsDisagreeOrPassTheCatalogCaps() throws {
    #expect(throws: Never.self) { _ = try CatalogIndex.decode(Self.indexText(count: 3, shards: [("a.json", 1, 10), ("b.json", 2, 10)])) }
    #expect(Self.code { try CatalogIndex.decode(Self.indexText(count: 4, shards: [("a.json", 1, 10), ("b.json", 2, 10)])) } == "catalog.malformed")
    let big = (0..<5).map { ("s\($0).json", 1, CatalogLimits.shardBytes) }
    #expect(Self.code { try CatalogIndex.decode(Self.indexText(count: 5, shards: big)) } == "catalog.malformed")
    let many = (0..<41).map { ("s\($0).json", CatalogLimits.entriesPerShard, 10) }
    #expect(Self.code { try CatalogIndex.decode(Self.indexText(count: 41 * CatalogLimits.entriesPerShard, shards: many)) } == "catalog.malformed")
  }

  @Test func shouldRemoveInvisibleAndReorderingCharactersFromCatalogText() throws {
    let text = #"""
      [{"id":"n","revision":"r","title":"Salt\u202e & \u200bStatic\u2066\nII","author":"Ines\u0007 Okafor\ufeff","chapters":1,"novel":"n.json",
        "description":"Line one\nLine\ttwo\u0000\u2069","tags":["sci\u200d-fi"],"language":"en-GB"}]
      """#
    let data = Data(text.utf8)
    let entry = try #require(try CatalogShard.decode(data, as: try Self.shard(for: data)).entries.first)
    #expect(entry.title == "Salt & Static II")
    #expect(entry.author == "Ines Okafor")
    #expect(entry.description == "Line one\nLine\ttwo")
    #expect(entry.tags == ["sci-fi"])
    #expect(entry.language == "en-GB")
    let index = Data(
      #"{"format":"com.shadow.apps.reader.catalog","version":1,"name":"\u202eRepo\u0000","contact":"a@b","updatedAt":"2026-12-06T08:00:00Z","count":0,"shards":[]}"#
        .utf8)
    #expect(try CatalogIndex.decode(index).name == "Repo")
  }

  @Test func shouldSkipEntriesWhoseTextIsOnlyInvisibleOrWhoseLanguageIsNotATag() throws {
    let text = #"""
      [{"id":"a","revision":"r","title":"\u200b\u202e","chapters":1,"novel":"a.json"},
       {"id":"b","revision":"r","title":"B","chapters":1,"novel":"b.json","language":"en_US"},
       {"id":"c","revision":"r","title":"C","chapters":1,"novel":"c.json","tags":["\u200b"]},
       {"id":"d","revision":"r","title":"D","chapters":1,"novel":"d.json","status":"\#(String(repeating: "x", count: CatalogLimits.tagBytes + 1))"},
       {"id":"e","revision":"r e","title":"E","chapters":1,"novel":"e.json"},
       {"id":"f","revision":"r","title":"F","chapters":1,"novel":"f.json"}]
      """#
    let data = Data(text.utf8)
    let decoded = try CatalogShard.decode(data, as: try Self.shard(for: data))
    #expect(decoded.entries.map(\.id.text) == ["f"])
    #expect(decoded.skipped == 5)
  }

  @Test func shouldKeepTheFirstEntryOfANovelAShardListsTwice() throws {
    let entries = [try F.entry("n-1", title: "First"), try F.entry("n-1", title: "Second"), try F.entry("n-2", title: "Other")]
    let (shard, data) = try F.shard("s.json", entries: entries)
    let decoded = try CatalogShard.decode(data, as: shard)
    #expect(decoded.entries.map(\.title) == ["First", "Other"])
    #expect(decoded.skipped == 1)
  }

  @Test func shouldBoundChapterNumbersAndOpenEndedStrings() throws {
    let chapter = { (number: Int) in
      Data(#"{"id":"n","revision":"r","chapters":[{"id":"c","number":\#(number),"sha256":"\#(String(repeating: "c", count: 64))","bytes":1,"path":"c.md"}]}"#.utf8)
    }
    #expect(Self.code { try NovelManifest.decode(chapter(-1)) } == "catalog.malformed")
    #expect(Self.code { try NovelManifest.decode(chapter(CatalogLimits.chapterNumber + 1)) } == "catalog.malformed")
    #expect(try NovelManifest.decode(chapter(0)).chapters.first?.number == 0)
    let longSearch = String(repeating: "s", count: CatalogLimits.textBytes + 1)
    let index = Data(
      (Self.indexHead + #""count":0,"shards":[],"capabilities":{"search":"\#(longSearch)"}}"#)
        .utf8)
    #expect(try CatalogIndex.decode(index).capabilities.search == nil)
  }

  @Test func shouldClipServerTextInErrorMessages() {
    let error = CatalogError.wrongFormat("\u{202E}" + String(repeating: "x", count: 500) + "\n")
    let description = error.errorDescription ?? ""
    #expect(!description.unicodeScalars.contains { $0.value == 0x202E || $0 == "\n" })
    #expect(description.count < 140)
  }

  @Test func shouldRefuseAStoredValidatorThatIsNotAHeaderValue() throws {
    #expect(throws: Never.self) { _ = try JSONDecoder().decode(CatalogValidator.self, from: Data(#"{"etag":"\"v1\""}"#.utf8)) }
    #expect(throws: (any Error).self) { _ = try JSONDecoder().decode(CatalogValidator.self, from: Data(#"{"etag":"v1\r\nX-Evil: 1"}"#.utf8)) }
    #expect(throws: (any Error).self) { _ = try JSONDecoder().decode(CatalogValidator.self, from: Data("{}".utf8)) }
  }

  @Test func shouldRefuseIdsAndOpenValuesThatCleaningWouldChange() throws {
    let digest = String(repeating: "d", count: 64)
    let manifest = { (image: String) in
      Data(#"{"id":"n","revision":"r","chapters":[],"images":[\#(image)]}"#.utf8)
    }
    #expect(try NovelManifest.decode(manifest(#"{"id":"ab","role":"scene","sha256":"\#(digest)","path":"i.jpg"}"#)).images.first?.id == "ab")
    for image in [
      #"{"id":"a\u200bb","role":"scene","sha256":"\#(digest)","path":"i.jpg"}"#, #"{"id":" ab","role":"scene","sha256":"\#(digest)","path":"i.jpg"}"#,
      #"{"id":"ab","role":"sc\u202eene","sha256":"\#(digest)","path":"i.jpg"}"#,
      #"{"id":"\#(String(repeating: "i", count: 257))","role":"scene","sha256":"\#(digest)","path":"i.jpg"}"#,
    ] {
      #expect(Self.code { try NovelManifest.decode(manifest(image)) } == "catalog.malformed", "\(image)")
    }
    #expect(Self.code { try NovelManifest.decode(Data(#"{"id":"n","revision":"r","status":"ongo\u200bing","chapters":[]}"#.utf8)) } == "catalog.malformed")
    let text = #"""
      [{"id":"a","revision":"r","title":"A","chapters":1,"novel":"a.json","status":"ongoing\u2069"},
       {"id":"b","revision":"r","title":"B","chapters":1,"novel":"b.json","kind":"comic\u0000"},
       {"id":"c","revision":"r","title":"C","chapters":1,"novel":"c.json","status":"serialised","kind":"comic"}]
      """#
    let data = Data(text.utf8)
    let decoded = try CatalogShard.decode(data, as: try Self.shard(for: data))
    #expect(decoded.entries.map(\.id.text) == ["c"])
    #expect(decoded.entries.first?.status == .unknown("serialised"))
  }

  @Test func shouldKeepInstantsUpToTheLastMillisecondOfYear9999() throws {
    let last = #"[{"id":"n","revision":"r","chapters":1,"at":"9999-12-31T23:59:59.999Z"}]"#
    let feed = try UpdatesFeed.decode(Data(last.utf8))
    #expect(feed.changes.first?.atMillis == 253_402_300_799_999)
    #expect(try UpdatesFeed.decode(try F.json(feed)) == feed)
    for text in ["10000-01-01T00:00:00Z", "1969-12-31T23:59:59Z"] {
      let beyond = Data(#"[{"id":"n","revision":"r","chapters":1,"at":"\#(text)"}]"#.utf8)
      #expect(try UpdatesFeed.decode(beyond).changes.isEmpty, "\(text)")
    }
  }

  private static let indexHead = #"{"format":"com.shadow.apps.reader.catalog","version":1,"name":"N","contact":"c","updatedAt":"2026-12-06T08:00:00Z","#

  static func shard(for data: Data) throws -> CatalogIndex.Shard {
    CatalogIndex.Shard(path: try CatalogFixtures.path("s.json"), count: 1, bytes: data.count, sha256: try CatalogFixtures.digest(of: data))
  }

  static func error<Value>(_ body: () throws -> Value) -> CatalogError? {
    do {
      _ = try body()
      return nil
    } catch let error as CatalogError {
      return error
    } catch {
      return nil
    }
  }

  static func code<Value>(_ body: () throws -> Value) -> String? {
    error(body)?.code
  }
}
