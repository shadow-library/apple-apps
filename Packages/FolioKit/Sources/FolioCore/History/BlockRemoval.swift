import ShadowCore
import ShadowStore

extension CommonField {
  /// What the value of a record's `removed` says. A block's removal is an object, which names the text that was seen going.
  static func isRemoved(_ value: JSONValue?) -> Bool { value.map { $0.boolValue ?? ($0.objectValue != nil) } ?? false }
}

extension BlockRecord {
  private static let seen = "seen"

  /// Removes a block, saying which of its texts the owner saw go. One that another device was still writing is not among them, and is kept as a conflict.
  static func remove(_ id: BlockID, seeing version: TextVersion, in transaction: inout WriteTransaction) throws(FolioError) {
    guard try !present(id.ref, in: transaction).isRemoved else { return }
    do throws(StoreError) {
      _ = try transaction.set(id.ref, [CommonField.removed.rawValue: .object([seen: version.stored])])
    } catch {
      throw .wrapping(error)
    }
  }

  /// The version of the text a block was removed with; nil for a block that is not removed, or was without saying.
  static func versionSeenGoing(_ state: EntityState?) -> TextVersion? {
    guard case .record(let record) = state else { return nil }
    return record[field: CommonField.removed.rawValue]?.value[seen].flatMap(TextVersion.init(stored:))
  }
}
