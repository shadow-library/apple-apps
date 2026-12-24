import ShadowCore

public struct TagRecord: IdentifiedFolioRecord, RemovableFolioRecord {
  public typealias Scope = TagScope

  public static let kind = FolioKind.tag

  public let id: TagID
  public var name: String
  public var color: FolioColor

  public init(id: TagID, name: String, color: FolioColor = .gray) {
    self.id = id
    self.name = name
    self.color = color
  }

  public init(id: TagID, reading reader: FolioMemberReader<TagField>) throws(FolioUnreadable) {
    let color: String? = try reader.optional(.color)
    self.init(id: id, name: try reader.required(.name), color: color.flatMap(FolioColor.init(rawValue:)) ?? .gray)
  }

  public var members: FolioMembers<TagField> {
    var members = FolioMembers<TagField>()
    members.put(.name, name)
    members.put(.color, color.rawValue)
    return members
  }
}

public struct PageTagRecord: KeyedFolioRecord, RemovableFolioRecord {
  public static let kind = FolioKind.pageTag

  public let page: PageID
  public let tag: TagID
  public var addedAt: Int64

  public init(page: PageID, tag: TagID, addedAt: Int64) {
    self.page = page
    self.tag = tag
    self.addedAt = addedAt
  }

  public init(key: FolioKey, reading reader: FolioMemberReader<PageTagField>) throws(FolioUnreadable) {
    guard case .pageTag(let page, let tag) = key else { throw .identity(key.ref) }
    self.init(page: page, tag: tag, addedAt: try reader.optional(.addedAt) ?? 0)
  }

  public var key: FolioKey { .pageTag(page, tag) }

  public var members: FolioMembers<PageTagField> {
    var members = FolioMembers<PageTagField>()
    members.put(.addedAt, addedAt)
    return members
  }
}
