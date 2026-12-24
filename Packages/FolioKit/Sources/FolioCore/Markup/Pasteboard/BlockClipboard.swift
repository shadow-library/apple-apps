import Foundation
import ShadowCore

/// Blocks as data for the clipboard and for dragging, with everything they have. The ids are those of the blocks that were copied: a paste gives new ones.
public enum BlockClipboard {
  /// The type to put the data on the pasteboard with, and the format it names itself.
  public static let format = "com.shadow.apps.folio.blocks"
  public static let version = 1

  public static func data(_ branches: [BlockBranch]) -> Data {
    let blocks = FlatBranches(branches).entries.map { entry -> JSONValue in
      var members: [String: JSONValue] = ["id": entry.block.id.stored, "type": entry.block.type.stored]
      if entry.depth > 0 { members["depth"] = entry.depth.stored }
      if !entry.block.text.isEmpty { members["text"] = entry.block.text.stored }
      if !entry.block.attributes.isEmpty { members["attributes"] = entry.block.attributes.stored }
      if entry.block.isChecked { members["checked"] = .bool(true) }
      return .object(members)
    }
    return CanonicalJSON.encode(.object(["format": .string(format), "version": version.stored, "blocks": .array(blocks)]))
  }

  /// A part of a text, as a paragraph of its own.
  public static func data(_ text: RichText) -> Data { data([BlockBranch(Block(.paragraph, text))]) }

  public static func branches(in data: Data, limits: MarkupLimits = MarkupLimits()) throws(FolioError) -> [BlockBranch] {
    try limits.check(bytes: data.count)
    let content: JSONValue
    do { content = try CanonicalJSON.decode(data, mode: .lenient) } catch { throw FolioError(.clipboardUnreadable, "The clipboard holds no blocks.", cause: error) }
    guard content["format"]?.stringValue == format, let version = content["version"].flatMap(Int.init(stored:)), let blocks = content["blocks"]?.arrayValue else {
      throw FolioError(.clipboardUnreadable, "The clipboard holds no blocks.")
    }
    guard version <= Self.version else { throw FolioError(.clipboardUnreadable, "The blocks were copied by a newer build.") }
    try limits.check(blocks: blocks.count)
    var list = FlatBranches()
    for entry in blocks {
      guard let id = entry["id"].flatMap(BlockID.init(stored:)), let type = entry["type"].flatMap(StoredChoice<BlockType>.init(stored:)) else {
        throw FolioError(.clipboardUnreadable, "A copied block has no id or type.")
      }
      let block = Block(
        id: id, type: type, text: entry["text"].flatMap(RichText.init(stored:)) ?? .empty,
        attributes: entry["attributes"].flatMap(BlockAttributes.init(stored:)) ?? BlockAttributes(),
        isChecked: entry["checked"]?.boolValue ?? false)
      list.entries.append(FlatBranches.Entry(depth: entry["depth"].flatMap(Int.init(stored:)) ?? 0, block: block))
    }
    return list.branches
  }
}
