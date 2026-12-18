import CryptoKit
import Foundation
import ShadowCore
import ShadowStore

@testable import AccrueCore

/// A vault's synced content as lines of canonical JSON, one per entity: registry version, kind, key, and the field values or appended item. The clocks,
/// which carry the replica and the store's wall clock, are left out, so the lines are the same whenever and wherever the seed runs.
enum ScenarioFingerprint {
  static let recordVariable = "ACCRUE_UITEST_SCENARIOS_RECORD"

  static var isRecording: Bool { ProcessInfo.processInfo.environment[recordVariable] == "1" }

  static func lines(of store: VaultStore) async throws -> [String] {
    let schemas = store.registry.schemas.filter { !$0.kind.rawValue.hasPrefix("_") }.sorted { $0.kind.rawValue < $1.kind.rawValue }
    let version = Int64(store.registry.version)
    return try await store.read { transaction in
      try schemas.flatMap { schema in
        try transaction.states(ofKind: schema.kind, scope: .vault).sorted { $0.ref < $1.ref }.map { ref, state in
          var line: [String: JSONValue] = ["registry": .int(version), "kind": .string(ref.kind.rawValue), "key": .string(ref.key.rawValue)]
          line.merge(try content(of: state)) { first, _ in first }
          return String(decoding: CanonicalJSON.encode(.object(line)), as: UTF8.self)
        }
      }
    }
  }

  static func sha256(of store: VaultStore) async throws -> String {
    let text = try await lines(of: store).map { "\($0)\n" }.joined()
    return SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
  }

  static func fixtureURL(of scenario: AccrueUITestScenario) -> URL {
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0..<4 { root.deleteLastPathComponent() }
    return root.appending(path: "Fixtures/uitest-scenarios/\(scenario.rawValue).sha256")
  }

  private static func content(of state: EntityState) throws -> [String: JSONValue] {
    switch state {
    case .purged:
      return ["purged": .bool(true)]
    case .record(let record):
      return ["fields": fields(record.fields)]
    case .appended(let appended):
      return ["item": .object(appended.item)]
    case .revisioned:
      throw AccrueFixtureError(description: "no Shadow Accrue kind is revisioned")
    }
  }

  private static func fields(_ fields: [ExactString: FieldState]) -> JSONValue {
    .object(Dictionary(fields.map { ($0.key.value, $0.value.value) }) { first, _ in first })
  }
}
