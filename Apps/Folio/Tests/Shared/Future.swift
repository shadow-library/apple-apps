import FolioCore
import ShadowCore
import ShadowStore

/// Stands for a newer version of the app on another device: it writes what this one has no type for, and says what is stored in a field, letter by letter.
nonisolated struct Future: Sendable {
  let workspace: FolioWorkspace

  init(_ workspace: FolioWorkspace) { self.workspace = workspace }

  func write(_ fields: [String: JSONValue], to ref: EntityRef) async throws {
    try await workspace.store.write { transaction in _ = try transaction.set(ref, fields) }
  }

  /// Nil also where the field was emptied.
  func field(_ name: String, of ref: EntityRef) async throws -> JSONValue? { try await fields([name], of: ref)[name] }

  /// Those of the fields that hold something.
  func fields(_ names: [String], of ref: EntityRef) async throws -> [String: JSONValue] {
    try await workspace.store.read { transaction in
      guard case .record(let record)? = try transaction.state(of: ref, scope: .vault) else { return [:] }
      var held = [String: JSONValue]()
      for name in names { if let value = record.fields[ExactString(name)]?.value, !value.isNull { held[name] = value } }
      return held
    }
  }

  /// One member of a field that holds an object.
  func member(_ name: String, in field: String, of ref: EntityRef) async throws -> JSONValue? {
    guard case .object(let members)? = try await self.field(field, of: ref) else { return nil }
    return members[name]
  }
}
