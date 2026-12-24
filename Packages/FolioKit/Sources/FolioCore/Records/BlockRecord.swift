import ShadowCore

public struct BlockPlace: OpenObject {
  public var page: PageID
  public var parent: BlockID?
  public var rank: Rank
  var rest = StoredRest()

  public init(page: PageID, parent: BlockID? = nil, rank: Rank) {
    self.page = page
    self.parent = parent
    self.rank = rank
  }

  init?(members: [String: JSONValue]) {
    guard let page = members["page"].flatMap(PageID.init(stored:)), let rank = members["rank"].flatMap(Rank.init(stored:)) else { return nil }
    self.init(page: page, parent: members["parent"].flatMap(BlockID.init(stored:)), rank: rank)
  }

  var members: [String: JSONValue] {
    var members: [String: JSONValue] = ["page": page.stored, "rank": rank.stored]
    members["parent"] = parent?.stored
    return members
  }

  /// Changes where a block is and keeps what a newer build says of its place.
  mutating func move(to page: PageID, parent: BlockID?, rank: Rank) {
    self.page = page
    self.parent = parent
    self.rank = rank
  }
}

/// How often each device changed a text. A version that does not cover another was written without having seen it, so where it takes the other's place, a text is
/// lost.
public struct TextVersion: Hashable, Sendable, StoredValue {
  public private(set) var counts: [String: Int]

  public init(_ counts: [String: Int] = [:]) {
    self.counts = counts
  }

  public init?(stored: JSONValue) {
    guard let members = stored.objectValue else { return nil }
    counts = members.compactMapValues { Int(stored: $0) }
  }

  public var stored: JSONValue { .object(counts.mapValues(\.stored)) }

  public func covers(_ other: TextVersion) -> Bool { other.counts.allSatisfy { counts[$0.key, default: 0] >= $0.value } }

  public func advanced(by device: String) -> TextVersion { TextVersion(counts.merging([device: 1]) { $0 + $1 }) }

  public func joined(with other: TextVersion) -> TextVersion { TextVersion(counts.merging(other.counts) { max($0, $1) }) }
}

public struct BlockText: OpenObject {
  public var text: RichText
  public var version: TextVersion
  var rest = StoredRest()

  public init(_ text: RichText, version: TextVersion = TextVersion()) {
    self.text = text
    self.version = version
  }

  init?(members: [String: JSONValue]) {
    guard let text = members["text"].flatMap(RichText.init(stored:)) else { return nil }
    self.init(text, version: members["version"].flatMap(TextVersion.init(stored:)) ?? TextVersion())
  }

  var members: [String: JSONValue] { ["text": text.stored, "version": version.stored] }
}

/// One block of a page. Type, text and attributes merge separately, so a device can turn a line into a heading while another types in it.
public struct BlockRecord: IdentifiedFolioRecord, RemovableFolioRecord {
  public typealias Scope = BlockScope

  public static let kind = FolioKind.block

  public let id: BlockID
  public var place: BlockPlace
  public var type: StoredChoice<BlockType>
  public var text: BlockText?
  public var attributes: BlockAttributes
  public var isChecked: Bool
  /// Of the texts in `attributes`.
  var attributeVersions = AttributeVersions()

  public init(id: BlockID, place: BlockPlace, type: StoredChoice<BlockType>, text: BlockText? = nil, attributes: BlockAttributes = BlockAttributes(), isChecked: Bool = false) {
    self.id = id
    self.place = place
    self.type = type
    self.text = text
    self.attributes = attributes
    self.isChecked = isChecked
  }

  public init(id: BlockID, reading reader: FolioMemberReader<BlockField>) throws(FolioUnreadable) {
    self.init(
      id: id, place: try reader.required(.place), type: try reader.required(.type), text: try reader.optional(.text),
      attributes: try reader.optional(.attributes) ?? BlockAttributes(), isChecked: try reader.optional(.checked) ?? false)
    let stored: JSONValue? = try reader.optional(.attributes)
    attributeVersions = stored?[AttributeMember.versions].flatMap(AttributeVersions.init(stored:)) ?? AttributeVersions()
  }

  public var members: FolioMembers<BlockField> {
    var members = FolioMembers<BlockField>()
    members.put(.place, place)
    members.put(.type, type)
    members.put(.text, text)
    var stored = attributes
    if !attributeVersions.isEmpty { stored.members[AttributeMember.versions] = attributeVersions.stored }
    members.put(.attributes, unlessEmpty: stored)
    members.put(.checked, isChecked ? true : nil)
    return members
  }
}
