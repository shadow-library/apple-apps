import Foundation
import ShadowCore
import ShadowSync

public enum PageVariant: String, CaseIterable, Hashable, Sendable {
  case page
  case folder
  case database
}

/// Where a page lives. A page of a template is never shown among the owner's pages.
public enum PageContainer: Hashable, Sendable {
  case workspace
  case page(PageID)
  /// A database's row.
  case database(PageID)
  case template(TemplateID)

  public var parent: PageID? {
    switch self {
    case .page(let id), .database(let id): id
    case .workspace, .template: nil
    }
  }

  var name: String {
    switch self {
    case .workspace: "workspace"
    case .page: "page"
    case .database: "database"
    case .template: "template"
    }
  }

  var ownerText: String? {
    switch self {
    case .workspace: nil
    case .page(let id), .database(let id): id.text
    case .template(let id): id.text
    }
  }

  init?(name: String, owner: String?) {
    switch name {
    case "workspace": self = .workspace
    case "page":
      guard let id = owner.flatMap({ PageID($0) }) else { return nil }
      self = .page(id)
    case "database":
      guard let id = owner.flatMap({ PageID($0) }) else { return nil }
      self = .database(id)
    case "template":
      guard let id = owner.flatMap({ TemplateID($0) }) else { return nil }
      self = .template(id)
    default: return nil
    }
  }
}

public struct PagePlace: Hashable, Sendable, StoredValue {
  public var container: PageContainer
  public var rank: Rank

  public init(_ container: PageContainer, rank: Rank) {
    self.container = container
    self.rank = rank
  }

  public init?(stored: JSONValue) {
    guard let members = stored.objectValue, let name = members["in"]?.stringValue, let container = PageContainer(name: name, owner: members["of"]?.stringValue),
      let rank = members["rank"].flatMap(Rank.init(stored:))
    else { return nil }
    self.init(container, rank: rank)
  }

  public var stored: JSONValue {
    var members: [String: JSONValue] = ["in": .string(container.name), "rank": rank.stored]
    members["of"] = container.ownerText.map { .string($0) }
    return .object(members)
  }
}

public enum PageIcon: Hashable, Sendable, StoredValue {
  case emoji(String)
  case symbol(String, FolioColor?)
  case image(BlobID)
  /// One this build does not know, such as a newer version's, kept as it is: it is shown as none, and the page stays readable.
  case unsupported(JSONValue)

  public init?(stored: JSONValue) {
    let members = stored.objectValue ?? [:]
    if let emoji = members["emoji"]?.stringValue {
      self = .emoji(emoji)
    } else if let symbol = members["symbol"]?.stringValue {
      self = .symbol(symbol, members["color"]?.stringValue.flatMap(FolioColor.init(rawValue:)))
    } else if let blob = members["blob"].flatMap(BlobID.init(stored:)) {
      self = .image(blob)
    } else {
      self = .unsupported(stored)
    }
  }

  public var stored: JSONValue {
    switch self {
    case .emoji(let text): .object(["emoji": .string(text)])
    case .symbol(let name, let color): .object(["symbol": .string(name)].merging(color.map { ["color": .string($0.rawValue)] } ?? [:]) { $1 })
    case .image(let blob): .object(["blob": blob.stored])
    case .unsupported(let stored): stored
    }
  }
}

public enum PageCover: Hashable, Sendable, StoredValue {
  case color(FolioColor)
  /// The offset is how far down the picture the visible band sits, in thousandths.
  case image(FileReference, offset: Int)
  /// One this build does not know, or a color it does not, as with `PageIcon`.
  case unsupported(JSONValue)

  public init?(stored: JSONValue) {
    let members = stored.objectValue ?? [:]
    if let color = members["color"]?.stringValue.flatMap(FolioColor.init(rawValue:)) {
      self = .color(color)
    } else if let file = members["file"].flatMap(FileReference.init(stored:)) {
      self = .image(file, offset: min(max(members["offset"].flatMap(Int.init(stored:)) ?? 500, 0), 1000))
    } else {
      self = .unsupported(stored)
    }
  }

  public var stored: JSONValue {
    switch self {
    case .color(let color): .object(["color": .string(color.rawValue)])
    case .image(let file, let offset): .object(["file": file.stored, "offset": offset.stored])
    case .unsupported(let stored): stored
    }
  }
}

public enum PageFont: String, CaseIterable, Hashable, Sendable {
  case sans
  case serif
  case mono
}

public struct PageLayout: StoredObject {
  public var members: [String: JSONValue] = [:]

  public init() {}

  public var font: PageFont {
    get { choice("font", .sans) }
    set { setChoice("font", newValue, default: .sans) }
  }

  public var isFullWidth: Bool {
    get { flag("full_width") }
    set { setFlag("full_width", newValue) }
  }

  public var usesSmallText: Bool {
    get { flag("small_text") }
    set { setFlag("small_text", newValue) }
  }
}

/// A page, a folder or a database. A database's rows are pages of their own, inside it.
public struct PageRecord: IdentifiedFolioRecord {
  public typealias Scope = PageScope

  public static let kind = FolioKind.page
  /// How long an edit leaves the page's edited time alone, so that typing does not write it with every save.
  public static let editedInterval: Int64 = 60_000

  public let id: PageID
  public let variant: StoredChoice<PageVariant>
  public let createdAt: Int64
  public var editedAt: Int64
  public var title: String
  public var icon: PageIcon?
  public var cover: PageCover?
  public var place: PagePlace
  public var summary: String
  /// Its place among the favourites; nil when it is none.
  public var favorite: Rank?
  public var layout: PageLayout
  public var isLocked: Bool
  /// When it was put in the trash, in milliseconds. Pages inside a trashed one are in the trash with it and keep no time of their own.
  public var trashedAt: Int64?

  public init(
    id: PageID, variant: PageVariant = .page, createdAt: Int64, title: String = "", icon: PageIcon? = nil, cover: PageCover? = nil, place: PagePlace, summary: String = "",
    editedAt: Int64? = nil, layout: PageLayout = PageLayout()
  ) {
    self.id = id
    self.variant = .known(variant)
    self.createdAt = createdAt
    self.editedAt = editedAt ?? createdAt
    self.title = title
    self.icon = icon
    self.cover = cover
    self.place = place
    self.summary = summary
    favorite = nil
    self.layout = layout
    isLocked = false
    trashedAt = nil
  }

  public init(id: PageID, reading reader: FolioMemberReader<PageField>) throws(FolioUnreadable) {
    self.id = id
    variant = try reader.required(.variant)
    createdAt = try reader.required(.createdAt)
    editedAt = try reader.optional(.editedAt) ?? createdAt
    title = try reader.optional(.title) ?? ""
    icon = try reader.optional(.icon)
    cover = try reader.optional(.cover)
    place = try reader.required(.place)
    summary = try reader.optional(.summary) ?? ""
    favorite = try reader.optional(.favorite)
    layout = try reader.optional(.layout) ?? PageLayout()
    isLocked = try reader.optional(.locked) ?? false
    trashedAt = try reader.optional(.trashed)
  }

  public var members: FolioMembers<PageField> {
    var members = FolioMembers<PageField>()
    members.put(.variant, variant)
    members.put(.createdAt, createdAt)
    members.put(.editedAt, editedAt == createdAt ? nil : editedAt)
    members.put(.title, title.isEmpty ? nil : title)
    members.put(.icon, icon)
    members.put(.cover, cover)
    members.put(.place, place)
    members.put(.summary, summary.isEmpty ? nil : summary)
    members.put(.favorite, favorite)
    members.put(.layout, unlessEmpty: layout)
    members.put(.locked, isLocked ? true : nil)
    members.put(.trashed, trashedAt)
    return members
  }

  /// Moves the edited time on, unless it was moved within the last interval.
  public mutating func touch(at now: Int64) {
    if now - editedAt >= Self.editedInterval { editedAt = now }
  }
}
