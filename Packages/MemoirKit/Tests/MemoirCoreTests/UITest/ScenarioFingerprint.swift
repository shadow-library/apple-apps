import CryptoKit
import Foundation
import ShadowCore
import ShadowStore

@testable import MemoirCore

/// A vault's synced content as lines of canonical JSON, one per entity: store, registry version, kind, key, and the field values, appended item or
/// revision bodies. What the store assigns on its own is left out, so the lines are the same whenever and wherever the seed runs: every HLC (field,
/// item, purge and revision clocks, which carry the replica and the store's wall clock) and the revision ids, which the store draws at random; revisions
/// are listed by generation, and the head is named by its generation.
enum ScenarioFingerprint {
  static let recordVariable = "MEMOIR_UITEST_SCENARIOS_RECORD"

  static var isRecording: Bool { ProcessInfo.processInfo.environment[recordVariable] == "1" }

  static func lines(of stores: MemoirStores) async throws -> [String] {
    var lines = [String]()
    for kind in MemoirStoreKind.allCases {
      let store = stores.store(kind)
      let schemas = store.registry.schemas.filter { !$0.kind.rawValue.hasPrefix("_") }.sorted { $0.kind.rawValue < $1.kind.rawValue }
      let version = Int64(store.registry.version)
      lines += try await store.read { transaction in
        try schemas.flatMap { schema in
          try transaction.states(ofKind: schema.kind, scope: .vault).sorted { $0.ref < $1.ref }.map { ref, state in
            var line: [String: JSONValue] = ["store": .string(kind.rawValue), "registry": .int(version), "kind": .string(ref.kind.rawValue), "key": .string(ref.key.rawValue)]
            line.merge(content(of: state)) { first, _ in first }
            return String(decoding: CanonicalJSON.encode(.object(line)), as: UTF8.self)
          }
        }
      }
    }
    return lines
  }

  static func sha256(of stores: MemoirStores) async throws -> String {
    let text = try await lines(of: stores).map { "\($0)\n" }.joined()
    return SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
  }

  static func fixtureURL(of scenario: MemoirUITestScenario) -> URL {
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0..<4 { root.deleteLastPathComponent() }
    return root.appending(path: "Fixtures/uitest-scenarios/\(scenario.rawValue).sha256")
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
}
