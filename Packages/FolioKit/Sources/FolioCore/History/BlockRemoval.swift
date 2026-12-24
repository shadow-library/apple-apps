import ShadowCore
import ShadowStore

extension CommonField {
  /// What the value of a record's `removed` says. A block's removal is an object, which names the texts that were seen going.
  static func isRemoved(_ value: JSONValue?) -> Bool { value.map { $0.boolValue ?? ($0.objectValue != nil) } ?? false }
}

extension BlockRecord {
  private static let text = "seen"
  private static let attributes = "attributes"

  /// Removes a block, saying which of its texts the owner saw go. One that another device was still writing is not among them, and is kept as a conflict.
  static func remove(_ id: BlockID, seeing versions: BlockVersions, in transaction: inout WriteTransaction) throws(FolioError) {
    guard try !present(id.ref, in: transaction).isRemoved else { return }
    var seen = [text: versions.text.stored]
    if !versions.attributes.isEmpty { seen[attributes] = versions.attributes.stored }
    do throws(StoreError) {
      _ = try transaction.set(id.ref, [CommonField.removed.rawValue: .object(seen)])
    } catch {
      throw .wrapping(error)
    }
  }

  /// The versions of the texts a block was removed with; nil for a block that is not removed, or was without saying.
  static func versionsSeenGoing(_ state: EntityState?) -> BlockVersions? {
    guard case .record(let record) = state, let seen = record[field: CommonField.removed.rawValue]?.value,
      let version = seen[text].flatMap(TextVersion.init(stored:))
    else { return nil }
    return BlockVersions(text: version, attributes: seen[attributes].flatMap(AttributeVersions.init(stored:)) ?? AttributeVersions())
  }
}
