import CryptoKit
import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import NovelForgeCore

/// `NOVELFORGE_UITEST_SCENARIOS_RECORD=1 swift test --package-path Packages/NovelForgeKit --filter NovelForgeUITestScenarioTests` rewrites the
/// fingerprints; every other run only compares.
@Suite("Novel Forge UI test scenarios", TestTimeLimit.standard)
struct NovelForgeUITestScenarioTests {
  private static let recordVariable = "NOVELFORGE_UITEST_SCENARIOS_RECORD"

  @Test("should name every scenario as the launch contract spells it and derive its novel from that name")
  func shouldNameEveryScenario() {
    for scenario in NovelForgeUITestScenario.allCases { #expect(UITestName.isValid(scenario.rawValue)) }
    #expect(NovelForgeUITestScenario(rawValue: "drafted-chapter") == .draftedChapter)
    #expect(NovelForgeUITestScenario.fresh.novel == nil)
    #expect(NovelForgeUITestScenario.draftedChapter.novel == derivedID("com.shadow.library.novelforgekit.uitest-scenario", "drafted-chapter.novel"))
  }

  @Test("should seed the same content whatever the store's clock reads, and match its recorded fingerprint", arguments: NovelForgeUITestScenario.allCases)
  func shouldMatchTheRecordedFingerprint(scenario: NovelForgeUITestScenario) async throws {
    let first = try await Self.seeded(scenario, clock: Date(timeIntervalSince1970: 1_780_000_000))
    let second = try await Self.seeded(scenario, clock: Date(timeIntervalSince1970: 1_790_000_000.5))
    let lines = try await Self.lines(of: first)

    #expect(try await Self.lines(of: second) == lines)
    let digest = SHA256.hash(data: Data(lines.map { "\($0)\n" }.joined().utf8)).map { String(format: "%02x", $0) }.joined()
    let url = Self.fixtureURL(of: scenario)
    if ProcessInfo.processInfo.environment[Self.recordVariable] == "1" {
      try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data("\(digest)\n".utf8).write(to: url, options: .atomic)
      return
    }
    let recorded = try? String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
    #expect(
      recorded == digest,
      """
      The \(scenario.rawValue) scenario no longer seeds the content Fixtures/uitest-scenarios/\(scenario.rawValue).sha256 records. If the change is meant, \
      rerun with \(Self.recordVariable)=1 and commit the new fingerprint.
      """)
  }

  @Test("should fingerprint a change to any seeded value")
  func shouldFingerprintAChange() async throws {
    let store = try await Self.seeded(.draftedChapter)
    let before = try await Self.lines(of: store)
    let novel = try #require(NovelForgeUITestScenario.draftedChapter.novel)

    try await store.writeDomain { transaction throws(DomainError) in
      var changes = NovelChanges()
      changes.theme = .set("Who keeps the record keeps the truth.")
      try Library.edit(novel: novel, changes, in: &transaction)
    }

    #expect(try await Self.lines(of: store) != before)
  }

  @Test("should leave a library that already holds a novel as it is")
  func shouldLeaveAFilledLibraryAlone() async throws {
    let store = try NovelForgeStore.openInMemory()
    try await store.writeDomain { transaction throws(DomainError) in _ = try Library.create(NewNovel(title: "Ashfall"), in: &transaction) }
    let before = try await Self.lines(of: store)

    try await NovelForgeUITestScenario.draftedChapter.seed(store)

    #expect(try await Self.lines(of: store) == before)
  }

  @Test("should seed a drafted first chapter and a planned second one, with nothing written for the fresh library")
  func shouldSeedTheChapters() async throws {
    let fresh = try await Self.seeded(.fresh)
    #expect(try await Self.lines(of: fresh).isEmpty)

    let store = try await Self.seeded(.draftedChapter)
    let novel = try #require(NovelForgeUITestScenario.draftedChapter.novel)
    let list = try await store.read { transaction in try ChapterList.load(novel, in: transaction) }
    let rows = try #require(list.rows.value)

    #expect(rows.map(\.chapter) == [1, 2])
    #expect(rows.map(\.stage) == [.drafted, .planned])
  }

  @Test("should seed the pictures of a library on disk, one placed in its chapter")
  func shouldSeedThePictures() async throws {
    let store = try await Self.seeded(.richNovel)
    let novel = try #require(NovelForgeUITestScenario.richNovel.novel)
    let images = try await store.read { transaction in try NovelImageList.load(novel, in: transaction) }.images
    #expect(images.count == 6)
    #expect(images.count { $0.role == .known(.reference) } == 3)
  }

  private static func seeded(_ scenario: NovelForgeUITestScenario, clock: Date = Date()) async throws -> VaultStore {
    let store = try scenario == .richNovel ? NovelForgeStore.open(at: diskLocation(), wallClock: { clock }) : NovelForgeStore.openInMemory(wallClock: { clock })
    try await scenario.seed(store)
    return store
  }

  private static func diskLocation() throws -> URL {
    let directory = FileManager.default.temporaryDirectory.appending(path: "nf-scenario-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory.appending(path: "main.sqlite")
  }

  /// One line of canonical JSON per entity: kind, key and the field values, appended item or revision bodies. Every HLC, the revision ids and the blob ids,
  /// which the store draws at random, are left out, so the lines are the same whenever the seed runs; revisions are listed by generation.
  private static func lines(of store: VaultStore) async throws -> [String] {
    let schemas = store.registry.schemas.filter { !$0.kind.rawValue.hasPrefix("_") }.sorted { $0.kind.rawValue < $1.kind.rawValue }
    return try await store.read { transaction in
      try schemas.flatMap { schema in
        try transaction.states(ofKind: schema.kind, scope: .vault).sorted { $0.ref < $1.ref }.map { ref, state in
          var line: [String: JSONValue] = ["kind": .string(ref.kind.rawValue), "key": .string(ref.key.rawValue)]
          line.merge(content(of: state)) { first, _ in first }
          if ref.kind == NovelForgeKind.image.entityKind, case .object(var fields)? = line["fields"] {
            fields[ImageField.blob.rawValue] = nil
            line["fields"] = .object(fields)
          }
          return String(decoding: CanonicalJSON.encode(.object(line)), as: UTF8.self).replacing(/"draft":"v:[0-9a-f]+"/, with: "\"draft\":null")
        }
      }
    }
  }

  private static func content(of state: EntityState) -> [String: JSONValue] {
    switch state {
    case .purged:
      return ["purged": .bool(true)]
    case .record(let record):
      return ["fields": fields(record.fields)]
    case .appended(let appended):
      return ["item": .object(appended.item)]
    case .revisioned(let document):
      let revisions = document.revisions.values.sorted { lhs, rhs in
        guard lhs.generation == rhs.generation else { return lhs.generation < rhs.generation }
        return CanonicalJSON.encode(lhs.body).lexicographicallyPrecedes(CanonicalJSON.encode(rhs.body))
      }
      var content: [String: JSONValue] = [
        "fields": fields(document.fields), "marks": .array(document.marks.keys.map(\.value).sorted().map(JSONValue.string)),
        "revisions": .array(revisions.map { .object(["generation": .int($0.generation), "body": $0.body]) }),
      ]
      if let head = document.headRevision.flatMap({ document.revisions[ExactString($0)] }) { content["head"] = .int(head.generation) }
      return content
    }
  }

  private static func fields(_ fields: [ExactString: FieldState]) -> JSONValue {
    .object(Dictionary(fields.map { ($0.key.value, $0.value.value) }) { first, _ in first })
  }

  private static func fixtureURL(of scenario: NovelForgeUITestScenario) -> URL {
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0..<4 { root.deleteLastPathComponent() }
    return root.appending(path: "Fixtures/uitest-scenarios/\(scenario.rawValue).sha256")
  }
}
