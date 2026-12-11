import Foundation
import ShadowSyncS3
import Testing

@testable import ReaderCore

@Suite("Changes-only updates for every access kind", TestTimeLimit.standard)
struct UpdateChangesOnlyProofTests {
  private static let salt = novel("salt-and-static-3f1c", "Salt and Static", seed: 1)
  private static let lantern = novel("lantern-keeper-77aa", "Lantern Keeper", seed: 2)
  private static let tide = novel("tidewater-9d20", "Tidewater", seed: 3)

  private static func novel(_ id: String, _ title: String, seed: UInt8) -> SiteNovel {
    SiteNovel(
      id: id, title: title,
      chapters: [.numbered(1, "# \(title)\n\nThe first chapter of \(title)."), .numbered(2, "# Two\n\nThe second chapter of \(title).")],
      images: [SiteImage(role: "cover", chapter: nil, data: SiteImage.png(seed))])
  }

  private static func revised(_ novel: SiteNovel, adding chapters: FixtureChapter...) -> SiteNovel {
    novel.with {
      $0.revision = "rev-2"
      $0.chapters += chapters
    }
  }

  private struct World {
    let harness: UpdateHarness
    let access: ProofAccess
    let engine: UpdateEngine
    var wire: ProofWire { access.wire }
  }

  private static func run(_ kind: ProofKind, _ body: (World) async throws -> Void) async throws {
    try await UpdateHarness.run(at: kind.address) { harness in
      let access = try ProofAccess(kind, server: harness.site.server)
      let engine = harness.engine(through: access.wire, credentials: access.credentials)
      let world = World(harness: harness, access: access, engine: engine)
      try harness.site.publish([salt, lantern, tide], shardSize: 1)
      for novel in [salt, lantern, tide] { try await harness.followAndDownload(novel, through: engine) }
      let baseline = try await engine.check()
      #expect(baseline.failures.isEmpty)
      #expect(baseline.available.isEmpty)
      try await body(world)
    }
  }

  private static func chapterPath(_ novel: SiteNovel, _ number: Int) -> String {
    novel.chapterPath(novel.chapters[number - 1])
  }

  private static func tag(_ path: String, _ status: Int, validated: Bool = false) -> String {
    "\(path)\(validated ? " [if-none-match]" : "") -> \(status)"
  }

  private static func etag(of path: String, before mark: Int, on wire: ProofWire) -> String? {
    wire.entries.prefix(mark).last { $0.path == path && $0.etag != nil }?.etag
  }

  @Test(arguments: ProofKind.allCases) func shouldCostExactlyTwoConditionalRequestsWhenNothingChanged(_ kind: ProofKind) async throws {
    try await Self.run(kind) { world in
      let mark = world.wire.mark
      let report = try await world.engine.check()
      #expect(report.failures.isEmpty)
      #expect(report.available.isEmpty)
      #expect(world.wire.lines(since: mark) == [Self.tag("index.json", 304, validated: true), Self.tag("updates.json", 304, validated: true)])
      for entry in world.wire.since(mark) { #expect(entry.ifNoneMatch == Self.etag(of: entry.path, before: mark, on: world.wire)) }
      #expect(world.access.violations(since: 0) == [])
    }
  }

  @Test(arguments: ProofKind.allCases) func shouldCostTheIndexOneShardTheFeedOneManifestAndOneChapterForOneNewChapter(_ kind: ProofKind) async throws {
    try await Self.run(kind) { world in
      let site = world.harness.site
      let grown = Self.revised(Self.lantern, adding: .numbered(3, "# Three\n\nThe lamp went out over the water."))
      try site.publish([Self.salt, grown, Self.tide], shardSize: 1)
      let mark = world.wire.mark
      let update = try #require(try await world.engine.check().available.first)
      #expect(update.novel.text == grown.id)
      #expect(update.revision == "rev-2")
      #expect(
        world.wire.lines(since: mark) == [
          Self.tag("index.json", 200, validated: true), Self.tag("shards/0001.json", 200), Self.tag("updates.json", 200, validated: true),
          Self.tag(grown.manifestPath, 200, validated: true),
        ])
      for entry in world.wire.since(mark) where entry.ifNoneMatch != nil { #expect(entry.ifNoneMatch == Self.etag(of: entry.path, before: mark, on: world.wire)) }

      let applied = world.wire.mark
      let outcome = try await world.engine.apply(update)
      #expect(outcome.requestedFiles == 1)
      #expect(world.wire.lines(since: applied) == [Self.tag(Self.chapterPath(grown, 3), 200)])
      #expect(try await world.harness.text("chapter-3", of: grown).contains("lamp went out"))
      #expect(world.access.violations(since: 0) == [])

      let after = world.wire.mark
      #expect(try await world.engine.check().available.isEmpty)
      #expect(world.wire.lines(since: after) == [Self.tag("index.json", 304, validated: true), Self.tag("updates.json", 304, validated: true)])
      #expect(world.access.violations(since: 0) == [])
    }
  }

  private static func resumable(_ world: World) async throws -> (novel: SiteNovel, update: AvailableUpdate, big: String, small: String, size: Int) {
    let big = FixtureChapter.numbered(3, "# Three\n\n" + String(repeating: "The tide came in over the salt road. ", count: 700))
    let small = FixtureChapter.numbered(4, "# Four\n\nIt went out again.")
    let grown = revised(salt, adding: big, small)
    let site = world.harness.site
    try site.publish([grown, lantern, tide], shardSize: 1)
    let path = grown.chapterPath(big)
    site.server.serve(path, Data(big.text.utf8), etag: "\"big-v1\"")
    let update = try #require(try await world.engine.check().available.first)
    return (grown, update, path, grown.chapterPath(small), Data(big.text.utf8).count)
  }

  @Test(arguments: ProofKind.allCases) func shouldResumeAStoppedDownloadWithRangeFromWhereItStopped(_ kind: ProofKind) async throws {
    try await Self.run(kind) { world in
      let (grown, update, big, small, size) = try await Self.resumable(world)
      #expect(size > 16_384)
      world.wire.cut(big, after: 8_192)
      let first = world.wire.mark
      let failure = await Self.failure { try await world.engine.apply(update) }
      #expect(failure == "catalog.transport")
      #expect(world.wire.lines(since: first).sorted() == [Self.tag(big, 200), Self.tag(small, 200)])

      let second = world.wire.mark
      let outcome = try await world.engine.apply(update)
      #expect(outcome.requestedFiles == 2)
      #expect(world.wire.lines(since: second) == ["\(big) [range bytes=8192-] [if-range \"big-v1\"] -> 206"])
      #expect(try await world.harness.text("chapter-3", of: grown).hasPrefix("# Three"))
      #expect(try await world.harness.text("chapter-3", of: grown).utf8.count == size)
      #expect(try await world.harness.text("chapter-4", of: grown) == "# Four\n\nIt went out again.")
      #expect(world.access.violations(since: 0) == [])
    }
  }

  @Test(arguments: ProofKind.allCases) func shouldRestartOnlyTheFileWhoseHostIgnoresRange(_ kind: ProofKind) async throws {
    try await Self.run(kind) { world in
      let (grown, update, big, small, size) = try await Self.resumable(world)
      world.wire.ignoreRange()
      world.wire.cut(big, after: 8_192)
      let first = world.wire.mark
      #expect(await Self.failure { try await world.engine.apply(update) } == "catalog.transport")

      let second = world.wire.mark
      _ = try await world.engine.apply(update)
      #expect(world.wire.lines(since: second) == ["\(big) [range bytes=8192-] [if-range \"big-v1\"] -> 200"])
      #expect(world.wire.since(first).filter { $0.path == small }.count == 1)
      #expect(world.wire.since(first).filter { $0.path == big }.count == 2)
      #expect(try await world.harness.text("chapter-3", of: grown).utf8.count == size)
      #expect(try await world.harness.text("chapter-4", of: grown) == "# Four\n\nIt went out again.")
      #expect(world.access.violations(since: 0) == [])
    }
  }

  @Test func shouldFlagARequestThatLacksItsCredentialOrGoesElsewhere() async throws {
    for kind in ProofKind.allCases {
      let server = CatalogServer()
      let access = try ProofAccess(kind, server: server)
      var request = URLRequest(url: try #require(URL(string: "https://elsewhere.example/library/index.json")))
      request.setValue("novel-catalog", forHTTPHeaderField: "User-Agent")
      request.httpShouldHandleCookies = false
      _ = try? await access.wire.stream(request)
      #expect(access.violations(since: 0).isEmpty == false, "\(kind)")

      let bare = access.wire.mark
      var own = URLRequest(url: try #require(URL(string: kind.address + "index.json" + (kind == .gitHub ? "?ref=main" : ""))))
      own.setValue("novel-catalog", forHTTPHeaderField: "User-Agent")
      own.httpShouldHandleCookies = false
      _ = try? await access.wire.stream(own)
      #expect((kind == .plain) == access.violations(since: bare).isEmpty, "\(kind)")
    }
  }

  @Test func shouldProveR2AndAmazonAtTheirOwnAddressesAndRegions() {
    let account = ProofKind.account
    #expect(ProofKind.r2.address == "https://\(account).r2.cloudflarestorage.com/novels/reader/")
    #expect(ProofKind.r2eu.address == "https://\(account).eu.r2.cloudflarestorage.com/novels/reader/")
    #expect(ProofKind.amazon.address == "https://novels.s3.eu-west-1.amazonaws.com/reader/")
    #expect([ProofKind.r2, .r2eu].map(\.region) == ["auto", "auto"])
    #expect(ProofKind.amazon.region == "eu-west-1")
  }

  @Test func shouldVerifyASignatureWithoutTheSignersHelpAndRefuseATamperedOne() throws {
    let instant = Date(timeIntervalSince1970: 1_369_353_600)
    let keyID = "AKIAIOSFODNN7EXAMPLE"
    let secret = "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY"
    var request = URLRequest(url: try #require(URL(string: "https://examplebucket.s3.amazonaws.com/test.txt")))
    request.setValue("bytes=0-9", forHTTPHeaderField: "Range")
    let signed = try S3RequestSigner(credentials: S3Credentials(accessKeyID: keyID, secretAccessKey: secret), region: "us-east-1").sign(request, at: instant)
    #expect(signed.value(forHTTPHeaderField: "Authorization")?.hasSuffix("Signature=f0e8bdb87c964420e857bd35b5d6ed310bd44f0170aba48dd91039c6036bdb41") == true)
    #expect(SigV4Check.violations(in: signed, keyID: keyID, secret: secret, region: "us-east-1", at: instant) == [])

    func tampered(_ change: (inout URLRequest) -> Void) -> [String] {
      var copy = signed
      change(&copy)
      return SigV4Check.violations(in: copy, keyID: keyID, secret: secret, region: "us-east-1", at: instant)
    }
    #expect(tampered { $0.url = URL(string: "https://examplebucket.s3.amazonaws.com/other.txt") }.contains("signature does not verify"))
    #expect(tampered { $0.url = URL(string: "https://evilbucket.s3.amazonaws.com/test.txt") }.contains("signature does not verify"))
    #expect(tampered { $0.setValue("bytes=0-99", forHTTPHeaderField: "Range") }.contains("signature does not verify"))
    #expect(tampered { $0.setValue(nil, forHTTPHeaderField: "Range") }.contains("signature does not verify"))
    #expect(tampered { $0.setValue("20130524T000001Z", forHTTPHeaderField: "x-amz-date") } != [])
    #expect(tampered { $0.setValue(nil, forHTTPHeaderField: "Authorization") } == ["no Authorization"])
    #expect(SigV4Check.violations(in: signed, keyID: keyID, secret: "wrong", region: "us-east-1", at: instant).contains("signature does not verify"))
    #expect(SigV4Check.violations(in: signed, keyID: keyID, secret: secret, region: "eu-west-1", at: instant) != [])
  }

  private static func failure(_ body: () async throws -> some Any) async -> String? {
    do {
      _ = try await body()
      return nil
    } catch let error as UpdateError {
      return error.code
    } catch {
      return "\(error)"
    }
  }
}
