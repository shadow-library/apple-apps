import ShadowCore
import ShadowSync

/// A file the workspace holds: its bytes are a blob, named here so that the blob stays alive as long as a record names it.
public struct FileReference: Hashable, Sendable {
  public var blob: BlobID
  public var name: String
  /// A uniform type identifier, such as `public.png`.
  public var type: String
  public var bytes: Int
  public var width: Int?
  public var height: Int?

  public init(blob: BlobID, name: String, type: String, bytes: Int, width: Int? = nil, height: Int? = nil) {
    self.blob = blob
    self.name = name
    self.type = type
    self.bytes = bytes
    self.width = width
    self.height = height
  }
}

extension FileReference: StoredValue {
  public init?(stored: JSONValue) {
    guard let members = stored.objectValue, let blob = members["blob"].flatMap(BlobID.init(stored:)) else { return nil }
    self.init(
      blob: blob, name: members["name"]?.stringValue ?? "", type: members["type"]?.stringValue ?? "public.data", bytes: members["bytes"].flatMap(Int.init(stored:)) ?? 0,
      width: members["width"].flatMap(Int.init(stored:)), height: members["height"].flatMap(Int.init(stored:)))
  }

  public var stored: JSONValue {
    var members: [String: JSONValue] = ["blob": blob.stored, "name": .string(name), "type": .string(type), "bytes": bytes.stored]
    members["width"] = width?.stored
    members["height"] = height?.stored
    return .object(members)
  }
}
