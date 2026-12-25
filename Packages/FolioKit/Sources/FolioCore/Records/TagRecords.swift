import ShadowCore

public struct TagRecord: IdentifiedFolioRecord, RemovableFolioRecord {
  public typealias Scope = TagScope

  public static let kind = FolioKind.tag

  public internal(set) var id: TagID
  public var name: String
  var keptColor: Kept<FolioColor>

  /// Gray for one only a newer build knows.
  public var color: FolioColor {
    get { keptColor.value ?? .gray }
    set { keptColor.value = newValue }
  }

  public var hasUnknownColor: Bool { keptColor.isUnknown }

  public init(id: TagID, name: String, color: FolioColor = .gray) {
    self.id = id
    self.name = name
    keptColor = Kept(color)
  }

  public init(id: TagID, reading reader: FolioMemberReader<TagField>) throws(FolioUnreadable) {
    self.id = id
    name = try reader.required(.name)
    keptColor = reader.kept(.color)
  }

  public var members: FolioMembers<TagField> {
    var members = FolioMembers<TagField>()
    members.put(.name, name)
    members.put(.color, keptColor)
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
