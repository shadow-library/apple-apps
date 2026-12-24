import Foundation
import ShadowCore
import ShadowStore
import ShadowSync

@testable import FolioCore

/// A workspace's synced content as lines of canonical JSON, one for each record. What the store assigns by itself is left out (every timestamp, which carries the
/// replica and the store's clock), and a blob's id, which is drawn at random, is replaced by the digest of its bytes, so the lines are the same whenever and
/// wherever a seed runs.
enum FolioScenarioFingerprint {
  static let recordVariable = "FOLIO_UITEST_SCENARIOS_RECORD"

  static var isRecording: Bool { ProcessInfo.processInfo.environment[recordVariable] == "1" }

  static func lines(of workspace: FolioWorkspace) async throws -> [String] {
    let entities = try await workspace.store.read { transaction in
      try FolioSchema.entities.sorted { $0.kind.rawValue < $1.kind.rawValue }.flatMap { schema in
        try transaction.states(ofKind: schema.kind, scope: .vault).sorted { $0.ref < $1.ref }.map { ref, state -> JSONValue in
          guard case .record(let record) = state else { return .object(["kind": .string(ref.kind.rawValue), "key": .string(ref.key.rawValue)]) }
          let fields = Dictionary(record.fields.map { ($0.key.value, $0.value.value) }) { first, _ in first }
          return .object([
            "registry": .int(Int64(FolioSchema.version)), "kind": .string(ref.kind.rawValue), "key": .string(ref.key.rawValue), "fields": .object(fields),
          ])
        }
      }
    }
    var digests = [String: String]()
    var lines = [String]()
    for entity in entities { lines.append(String(decoding: CanonicalJSON.encode(try await naming(entity, in: workspace, &digests)), as: UTF8.self)) }
    return lines
  }

  static func sha256(of lines: [String]) -> String { sha256Hex(Data(lines.map { "\($0)\n" }.joined().utf8)) }

  private static func naming(_ value: JSONValue, in workspace: FolioWorkspace, _ digests: inout [String: String]) async throws -> JSONValue {
    switch value {
    case .string(let text):
      guard let id = BlobID(text) else { return value }
      if digests[text] == nil, let url = try await workspace.localURL(of: id) { digests[text] = sha256Hex(try Data(contentsOf: url)) }
      return digests[text].map { .string("blob:\($0)") } ?? value
    case .array(let items):
      var named = [JSONValue]()
      for item in items { named.append(try await naming(item, in: workspace, &digests)) }
      return .array(named)
    case .object(let members):
      var named = [String: JSONValue]()
      for (key, member) in members { named[key] = try await naming(member, in: workspace, &digests) }
      return .object(named)
    case .null, .bool, .int: return value
    }
  }
}
