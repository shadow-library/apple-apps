import Foundation
import ShadowCore
import ShadowStore
import ShadowTestSupport
import Testing

@testable import FolioCore

/// Takes every kind of record, puts something of a newer build at every place it could be, and expects this build to show the rest and to lose nothing of it.
@Suite("Records of a newer version", TestTimeLimit.standard)
struct NewerVersionTests {
  private struct Variation {
    let name: String
    let fields: [String: JSONValue]
    let unknown: NewerRecord.Unknown?
  }

  /// The record as it is, one for each object in it with a member more, and one for each value a newer build could have others for.
  private static func variations(of record: NewerRecord, _ fields: [String: JSONValue]) throws -> [Variation] {
    let more: JSONValue = ["deep": ["words", 1, ["deeper": true]]]
    let objects = fields.sorted { $0.key < $1.key }.filter { $0.key != "natural_key" }.flatMap { $0.value.objects(under: JSONPath([$0.key])) }
    let plain = Variation(name: "nothing new", fields: fields, unknown: nil)
    return try [plain] + objects.map { path in Variation(name: "\(path).later", fields: try setting(path.appending("later"), to: more, in: fields), unknown: nil) }
      + record.unknowns.map { Variation(name: "\($0.path) = \($0.value)", fields: try setting($0.path, to: $0.value, in: fields), unknown: $0) }
  }

  private static func setting(_ path: JSONPath, to value: JSONValue?, in fields: [String: JSONValue]) throws -> [String: JSONValue] {
    try #require(JSONValue.object(fields).setting(path.steps, to: value)?.objectValue)
  }

  private static func difference(_ first: [String: JSONValue], _ second: [String: JSONValue]) -> [String] {
    Set(first.keys).union(second.keys).sorted().filter { !sameJSON(first[$0], second[$0]) }.map { name in
      "\(name): \(first[name].map { String(decoding: CanonicalJSON.encode($0), as: UTF8.self) } ?? "none") is not "
        + (second[name].map { String(decoding: CanonicalJSON.encode($0), as: UTF8.self) } ?? "none")
    }
  }

  @Test func shouldCoverEveryKindAndMember() {
    let kinds = Dictionary(grouping: NewerRecord.all, by: \.kind)
    #expect(Set(kinds.keys) == Set(FolioKind.allCases))
    for (kind, records) in kinds {
      let set = records.reduce(into: Set<String>()) { $0.formUnion($1.make(UUID()).fields.keys) }
      #expect(records[0].names.subtracting(set).subtracting(kind == .version ? ["body_blob"] : []).isEmpty, "\(kind)")
    }
  }

  @Test(arguments: NewerRecord.all) func shouldReadWhatItKnowsAndWriteBackTheRest(_ record: NewerRecord) throws {
    let (ref, fields) = record.make(UUID())
    #expect(try Self.difference(record.read(ref, fields), fields).isEmpty)
    for variation in try Self.variations(of: record, fields) {
      #expect(try Self.difference(record.read(ref, variation.fields), variation.fields).isEmpty, "\(variation.name)")
      if let unknown = variation.unknown, let isTold = unknown.isTold {
        #expect(try isTold(ref, variation.fields), "\(variation.name) is not told")
        #expect(try !isTold(ref, fields), "\(unknown.path) is told of what is known")
      }
    }
  }

  @Test(arguments: NewerRecord.all) func shouldKeepTheRestThroughEveryEdit(_ record: NewerRecord) async throws {
    let desk = try TestDesk()
    var applied = [String: Int]()
    for edit in record.edits {
      let count = try await desk.workspace.store.write { transaction in
        var count = 0
        for index in try Self.variations(of: record, record.make(UUID()).fields).indices {
          let (ref, fields) = record.make(UUID())
          let variation = try Self.variations(of: record, fields)[index]
          _ = try transaction.set(ref, variation.fields)
          // How often a text was changed is counted alike by every version.
          if edit.path.description == "text.version.one", variation.name == "text.version.later" { continue }
          let isApplied = try edit.apply(ref, &transaction)
          count += isApplied ? 1 : 0
          let expected = isApplied ? try Self.setting(edit.path, to: edit.value, in: variation.fields) : variation.fields
          guard case .record(let stored)? = try transaction.state(of: ref, scope: .vault) else { throw CocoaError(.fileNoSuchFile) }
          let after = Dictionary(uniqueKeysWithValues: stored.fields.map { ($0.key.description, $0.value.value) }).filter { !$0.value.isNull }
          #expect(Self.difference(after, expected).isEmpty, "\(edit.path) where \(variation.name)")
        }
        return count
      }
      applied[edit.path.description, default: 0] += count
    }
    for edit in record.edits { #expect(applied[edit.path.description, default: 0] > 0, "\(edit.path) was never edited") }
  }
}
