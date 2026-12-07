import CryptoKit
import Foundation
import ShadowCore
import ShadowStore
import ShadowSync

@testable import ReaderCore

/// A library's synced content as lines of canonical JSON, one per entity: store, registry version, kind, key and field values. What the store assigns on
/// its own is left out (every HLC, which carries the replica and the store's wall clock), and a blob id, which is drawn at random, is replaced by the
/// digest of the bytes it names, so the lines are the same whenever and wherever the seed runs.
enum ReaderScenarioFingerprint {
  static let recordVariable = "READER_UITEST_SCENARIOS_RECORD"

  static var isRecording: Bool { ProcessInfo.processInfo.environment[recordVariable] == "1" }

  static func lines(of stores: ReaderStores) async throws -> [String] {
    var lines = [String]()
    for kind in ReaderStoreKind.allCases {
      let store = stores.store(kind)
      let schemas = store.registry.schemas.filter { !$0.kind.rawValue.hasPrefix("_") }.sorted { $0.kind.rawValue < $1.kind.rawValue }
      let version = Int64(store.registry.version)
      let entities = try await store.read { transaction in
        try schemas.flatMap { schema in
          try transaction.states(ofKind: schema.kind, scope: .vault).sorted { $0.ref < $1.ref }.map { ref, state -> [String: JSONValue] in
            var line: [String: JSONValue] = ["store": .string(kind.rawValue), "registry": .int(version), "kind": .string(ref.kind.rawValue), "key": .string(ref.key.rawValue)]
            line.merge(content(of: state)) { first, _ in first }
            return line
          }
        }
      }
      let blobs = try VaultBlobs(store: store)
      for entity in entities {
        lines.append(String(decoding: CanonicalJSON.encode(try await naming(.object(entity), in: blobs)), as: UTF8.self))
      }
    }
    return lines
  }

  static func sha256(of stores: ReaderStores) async throws -> String {
    let text = try await lines(of: stores).map { "\($0)\n" }.joined()
    return hex(Data(text.utf8))
  }

  static func fixtureURL(of scenario: ReaderUITestScenario) -> URL {
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0..<4 { root.deleteLastPathComponent() }
    return root.appending(path: "Fixtures/uitest-scenarios/\(scenario.rawValue).sha256")
  }

  private static func content(of state: EntityState) -> [String: JSONValue] {
    switch state {
    case .purged: ["purged": .bool(true)]
    case .record(let record): ["fields": fields(record.fields)]
    case .appended(let appended): ["item": .object(appended.item)]
    case .revisioned(let document): ["fields": fields(document.fields), "revisions": .int(Int64(document.revisions.count))]
    }
  }

  private static func fields(_ fields: [ExactString: FieldState]) -> JSONValue {
    .object(Dictionary(fields.map { ($0.key.value, $0.value.value) }) { first, _ in first })
  }

  /// A string that names a blob this store holds stands for the blob's bytes; a digest that merely looks like an id is held by no blob and stays.
  private static func naming(_ value: JSONValue, in blobs: VaultBlobs) async throws -> JSONValue {
    switch value {
    case .string(let text):
      guard let id = BlobID(text), let url = try await blobs.localURL(of: id) else { return value }
      return .string("blob:\(hex(try Data(contentsOf: url)))")
    case .array(let items):
      var named = [JSONValue]()
      for item in items { named.append(try await naming(item, in: blobs)) }
      return .array(named)
    case .object(let members):
      var named = [String: JSONValue]()
      for (key, member) in members { named[key] = try await naming(member, in: blobs) }
      return .object(named)
    default:
      return value
    }
  }

  private static func hex(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }
}
