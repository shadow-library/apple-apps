import ShadowCore
import ShadowSync

public enum VersionReason: String, CaseIterable, Hashable, Sendable {
  case automatic
  case named
  case beforeRestore = "before_restore"
}

/// A page as it was at one moment: its title, settings and every block. A short snapshot is kept in the record and a long one in a blob.
public struct VersionRecord: IdentifiedFolioRecord {
  public typealias Scope = VersionScope

  public static let kind = FolioKind.version

  public enum Body: Hashable, Sendable {
    case inline(JSONValue)
    case blob(BlobID)
  }

  public internal(set) var id: VersionID
  public internal(set) var page: PageID
  public let createdAt: Int64
  public let reason: StoredChoice<VersionReason>
  /// Set when the owner names the version, which keeps it from being thinned out.
  public var name: String?
  public let title: String
  public let digest: String
  public let blockCount: Int
  public let attachments: [BlobID]
  public let body: Body
  /// How long a body kept in a blob is, stored where a short one would be, so that a list can say it without the blob.
  public let blobBytes: Int?

  public init(
    id: VersionID, page: PageID, createdAt: Int64, reason: VersionReason, name: String? = nil, title: String, digest: String, blockCount: Int, attachments: [BlobID], body: Body,
    blobBytes: Int? = nil
  ) {
    self.id = id
    self.page = page
    self.createdAt = createdAt
    self.reason = .known(reason)
    self.name = name
    self.title = title
    self.digest = digest
    self.blockCount = blockCount
    self.attachments = attachments
    self.body = body
    if case .blob = body { self.blobBytes = blobBytes } else { self.blobBytes = nil }
  }

  public init(id: VersionID, reading reader: FolioMemberReader<VersionField>) throws(FolioUnreadable) {
    self.id = id
    page = try reader.required(.page)
    createdAt = try reader.required(.createdAt)
    reason = try reader.required(.reason)
    name = try reader.optional(.name)
    title = try reader.optional(.title) ?? ""
    digest = try reader.required(.digest)
    blockCount = try reader.optional(.blockCount) ?? 0
    attachments = try reader.optional(.attachments) ?? []
    if let blob: BlobID = try reader.optional(.bodyBlob) {
      body = .blob(blob)
      let bytes: JSONValue? = try reader.optional(.body)
      blobBytes = bytes.flatMap(Int.init(stored:))
    } else {
      body = .inline(try reader.required(.body))
      blobBytes = nil
    }
  }

  public var members: FolioMembers<VersionField> {
    var members = FolioMembers<VersionField>()
    members.put(.page, page)
    members.put(.createdAt, createdAt)
    members.put(.reason, reason)
    members.put(.name, name)
    members.put(.title, title)
    members.put(.digest, digest)
    members.put(.blockCount, blockCount)
    members.put(.attachments, attachments.isEmpty ? nil : attachments)
    switch body {
    case .inline(let json): members.put(.body, json)
    case .blob(let id):
      members.put(.bodyBlob, id)
      members.put(.body, blobBytes)
    }
    return members
  }
}

/// A text of a block that another device replaced without having seen it, kept until the owner takes it back or lets it go.
public struct ConflictRecord: IdentifiedFolioRecord, RemovableFolioRecord {
  public typealias Scope = ConflictScope

  public static let kind = FolioKind.conflict

  public let id: ConflictID
  public let page: PageID
  public let block: BlockID
  /// Which caption or cell of the block; nil for the block's own text.
  public let place: AttributePlace?
  public let text: RichText
  public let keptAt: Int64

  public init(id: ConflictID, page: PageID, block: BlockID, place: AttributePlace? = nil, text: RichText, keptAt: Int64) {
    self.id = id
    self.page = page
    self.block = block
    self.place = place
    self.text = text
    self.keptAt = keptAt
  }

  public init(id: ConflictID, reading reader: FolioMemberReader<ConflictField>) throws(FolioUnreadable) {
    self.init(
      id: id, page: try reader.required(.page), block: try reader.required(.block), place: try reader.optional(.place), text: try reader.required(.text),
      keptAt: try reader.optional(.keptAt) ?? 0)
  }

  public var members: FolioMembers<ConflictField> {
    var members = FolioMembers<ConflictField>()
    members.put(.page, page)
    members.put(.block, block)
    members.put(.place, place)
    members.put(.text, text)
    members.put(.keptAt, keptAt)
    return members
  }
}

/// The workspace's own settings, one record on every device. Choices about one device live in its defaults, never here.
public struct SettingsRecord: KeyedFolioRecord {
  public static let kind = FolioKind.settings
  public static let trashDayChoices = [7, 30, 90, 0]

  public var name: String
  public internal(set) var keptIcon: Kept<PageIcon>
  /// ISO weekday, 1 for Monday; nil follows the device.
  public var weekStart: Int?
  /// How long the trash keeps a page; 0 keeps it until the owner empties it.
  public var trashDays: Int
  public var starterAdded: Bool
  /// The template Quick Note uses.
  public var quickNoteTemplate: TemplateID?

  /// Nil for one of a kind only a newer build knows, which stays until another is set.
  public var icon: PageIcon? {
    get { keptIcon.value }
    set { keptIcon.value = newValue }
  }

  public var hasUnknownIcon: Bool { keptIcon.isUnknown }

  public init(name: String = "", icon: PageIcon? = nil, weekStart: Int? = nil, trashDays: Int = 30, starterAdded: Bool = false, quickNoteTemplate: TemplateID? = nil) {
    self.name = name
    keptIcon = Kept(icon)
    self.weekStart = weekStart.flatMap { (1...7).contains($0) ? $0 : nil }
    self.trashDays = max(trashDays, 0)
    self.starterAdded = starterAdded
    self.quickNoteTemplate = quickNoteTemplate
  }

  public init(key: FolioKey, reading reader: FolioMemberReader<SettingsField>) throws(FolioUnreadable) {
    self.init(
      name: try reader.optional(.name) ?? "", weekStart: try reader.optional(.weekStart), trashDays: try reader.optional(.trashDays) ?? 30,
      starterAdded: try reader.optional(.starterAdded) ?? false, quickNoteTemplate: try reader.optional(.quickNoteTemplate))
    keptIcon = reader.kept(.icon)
  }

  public var key: FolioKey { .settings }

  public var members: FolioMembers<SettingsField> {
    var members = FolioMembers<SettingsField>()
    members.put(.name, name.isEmpty ? nil : name)
    members.put(.icon, keptIcon)
    members.put(.weekStart, weekStart)
    members.put(.trashDays, trashDays == 30 ? nil : trashDays)
    members.put(.starterAdded, starterAdded ? true : nil)
    members.put(.quickNoteTemplate, quickNoteTemplate)
    return members
  }
}
