import Foundation
import ShadowCore
import ShadowStore
import ShadowSync

/// A page as it was at one moment, out of the store: what a version keeps. A database's snapshot has its columns, choices and views but not its rows, which are
/// pages with versions of their own; a row's has its cells.
public struct PageSnapshot: Equatable, Sendable {
  /// Raised only when an older build would misread what this one writes. A member an older build does not know is left alone.
  public static let format = 1

  public let variant: StoredChoice<PageVariant>
  public let title: String
  let keptIcon: Kept<PageIcon>
  let keptCover: Kept<PageCover>
  public let summary: String
  public let layout: PageLayout
  /// Sorted, since a page's tags have no order of their own.
  public let tags: [TagID]
  public private(set) var blocks: BlockTree
  /// Nil when the page was no database's row.
  public private(set) var cells: [PropertyID: CellValue]?
  public private(set) var database: DatabaseContent?
  /// How many blocks were kept in a form this build cannot read; always 0 for a page that was read from the workspace.
  public let skippedBlocks: Int

  public var icon: PageIcon? { keptIcon.value }
  public var cover: PageCover? { keptCover.value }

  public init(_ content: PageContent) {
    let page = content.page
    variant = page.variant
    title = page.title
    keptIcon = page.keptIcon
    keptCover = page.keptCover
    summary = page.summary
    layout = page.layout
    tags = Set(content.tags).sorted()
    blocks = Self.settled(content.blocks)
    if case .database = page.place.container { cells = content.cells } else { cells = nil }
    database = content.database
    skippedBlocks = 0
  }

  /// The page as it is now; nil when it is not in the workspace.
  public static func load(_ page: PageID, in reads: IndexReads) throws(FolioError) -> PageSnapshot? {
    guard try reads.page(page) != nil else { return nil }
    return try reads.bundle(of: [page], scope: .only).pages[page].map { PageSnapshot($0) }
  }

  /// Whether there is nothing in it that the owner put there.
  public var isBlank: Bool {
    title.isEmpty && keptIcon.stored == nil && keptCover.stored == nil && summary.isEmpty && tags.isEmpty && (cells ?? [:]).isEmpty && database == nil
      && blocks.placed.values.allSatisfy { $0.block.text.isEmpty && $0.block.type == .paragraph }
  }

  /// The same for equal content in equal order, whatever ranks hold the order.
  public var digest: String { sha256Hex(CanonicalJSON.encode(json(ranked: false))) }

  /// Every blob anything in it names, found by its form, so that one named in a member this build does not know is kept too.
  public var blobs: [BlobID] {
    var found = Set<BlobID>()
    var rest = [stored]
    while let value = rest.popLast() {
      switch value {
      case .string(let text): if let blob = BlobID(text) { found.insert(blob) }
      case .array(let elements): rest += elements
      case .object(let members): rest += members.values
      case .null, .bool, .int: continue
      }
    }
    return found.sorted()
  }

  /// The files and pictures the page showed, each once.
  public var files: [FileReference] {
    var seen = Set<BlobID>()
    var files = content(id: blocks.page, at: PagePlace(.workspace, rank: .first), createdAt: 0).files
    for icon in [icon] + blocks.ordered.map({ blocks[$0]?.attributes.icon }) {
      if case .image(let blob) = icon { files.append(FileReference(blob: blob, name: "", type: "public.image", bytes: 0)) }
    }
    return files.filter { seen.insert($0.blob).inserted }
  }

  /// The page to write as a new one.
  func content(id: PageID, at place: PagePlace, createdAt: Int64) -> PageContent {
    var page = PageRecord(id: id, createdAt: createdAt, title: title, place: place, summary: summary, layout: layout)
    page.variant = variant
    page.keptIcon = keptIcon
    page.keptCover = keptCover
    return PageContent(page, blocks: blocks, tags: tags, cells: cells ?? [:], database: database)
  }

  func renamed(_ ids: BundleIDs) -> PageSnapshot {
    guard !ids.isEmpty else { return self }
    var copy = self
    copy.blocks = blocks.renamedInPlace(ids)
    copy.cells = cells?.renamed(ids)
    copy.database = database?.renamed(ids)
    return copy
  }

  /// A block shown away from where its rank says, because its parent was gone, gets the rank of where it was shown, so that the ranks alone give the order.
  private static func settled(_ tree: BlockTree) -> BlockTree {
    var moved = [BlockID: PlacedBlock?]()
    for parent in [nil] + tree.placed.keys.map(Optional.some) {
      var last: (rank: Rank, id: BlockID)?
      for id in tree.children(of: parent) {
        guard var entry = tree.placed[id] else { continue }
        if let before = last, (entry.rank, id) <= (before.rank, before.id), let rank = Rank.between(before.rank, nil) {
          entry.rank = rank
          moved[id] = .some(entry)
        }
        last = (entry.rank, id)
      }
    }
    guard !moved.isEmpty else { return tree }
    var settled = tree
    settled.replace(moved)
    return settled
  }
}

extension PageSnapshot {
  var stored: JSONValue { json(ranked: true) }

  private func json(ranked: Bool) -> JSONValue {
    var members: [String: JSONValue] = ["format": Self.format.stored, "variant": variant.stored]
    if !title.isEmpty { members["title"] = .string(title) }
    members["icon"] = keptIcon.stored
    members["cover"] = keptCover.stored
    if !summary.isEmpty { members["summary"] = .string(summary) }
    if !layout.isEmpty { members["layout"] = layout.stored }
    if !tags.isEmpty { members["tags"] = tags.stored }
    members["blocks"] = .array(blocks.ordered.compactMap { id in blocks.placed[id].map { Self.json(id, $0, ranked: ranked) } })
    members["cells"] = cells.map { cells in .object(Dictionary(uniqueKeysWithValues: cells.map { ($0.key.text, $0.value.stored) })) }
    members["database"] = database.map { database in
      .object([
        "properties": .array(database.properties.map { Self.json($0, ranked: ranked) }), "options": .array(database.options.map { Self.json($0, ranked: ranked) }),
        "views": .array(database.views.map { Self.json($0, ranked: ranked) }),
      ])
    }
    return .object(members)
  }

  private static func json(_ id: BlockID, _ entry: PlacedBlock, ranked: Bool) -> JSONValue {
    let block = entry.block
    var members: [String: JSONValue] = ["id": id.stored, "type": block.type.stored]
    members["parent"] = entry.parent?.stored
    if ranked { members["rank"] = entry.rank.stored }
    if !block.text.isEmpty { members["text"] = block.text.stored }
    if !block.attributes.isEmpty { members["attributes"] = block.attributes.stored }
    if block.isChecked { members["checked"] = .bool(true) }
    return .object(members)
  }

  private static func json(_ record: some IdentifiedFolioRecord, ranked: Bool) -> JSONValue {
    var members = record.members.values
    members["id"] = record.id.stored
    if !ranked { members["rank"] = nil }
    return .object(members)
  }

  /// Reads what it can: only something that is no snapshot at all, or one a newer build wrote in another way, is refused.
  init(stored: JSONValue, of version: VersionID, page: PageID) throws(FolioError) {
    guard let members = stored.objectValue, let format = members["format"].flatMap(Int.init(stored:)) else { throw .versionUnreadable(version) }
    guard format <= Self.format else { throw .versionNewer(version, format: format) }
    variant = members["variant"].flatMap(StoredChoice.init(stored:)) ?? .known(.page)
    title = members["title"]?.stringValue ?? ""
    keptIcon = Kept(stored: members["icon"])
    keptCover = Kept(stored: members["cover"])
    summary = members["summary"]?.stringValue ?? ""
    layout = members["layout"].flatMap(PageLayout.init(stored:)) ?? PageLayout()
    tags = Set((members["tags"]?.arrayValue ?? []).compactMap(TagID.init(stored:))).sorted()
    let entries = members["blocks"]?.arrayValue ?? []
    blocks = Self.settled(Self.tree(of: entries, on: page))
    skippedBlocks = entries.count - blocks.count
    cells = members["cells"]?.objectValue.map { cells in
      Dictionary(cells.compactMap { name, value in PropertyID(name).flatMap { id in CellValue(stored: value).map { (id, $0) } } }) { first, _ in first }
    }
    database = members["database"]?.objectValue.map { database in
      DatabaseContent(properties: Self.records(database["properties"]), options: Self.records(database["options"]), views: Self.records(database["views"]))
    }
  }

  private static func tree(of entries: [JSONValue], on page: PageID) -> BlockTree {
    var last = [BlockID?: Rank]()
    let records = entries.compactMap { entry -> BlockRecord? in
      guard let id = entry["id"].flatMap(BlockID.init(stored:)), let type = entry["type"].flatMap(StoredChoice<BlockType>.init(stored:)) else { return nil }
      let parent = entry["parent"].flatMap(BlockID.init(stored:))
      let rank = entry["rank"].flatMap(Rank.init(stored:)) ?? Rank.between(last[parent], nil) ?? .first
      last[parent] = rank
      return BlockRecord(
        id: id, place: BlockPlace(page: page, parent: parent, rank: rank), type: type, text: entry["text"].map { BlockText(text(of: $0)) },
        attributes: entry["attributes"].flatMap(BlockAttributes.init(stored:)) ?? BlockAttributes(), isChecked: entry["checked"]?.boolValue ?? false)
    }
    var tree = BlockTree(records: records, of: page)
    tree.setVersions([:], [:])
    return tree
  }

  /// A span this build cannot read keeps its words.
  private static func text(of stored: JSONValue) -> RichText {
    RichText(stored: stored) ?? RichText((stored.arrayValue ?? []).compactMap { span in InlineSpan(stored: span) ?? span["t"]?.stringValue.map { InlineSpan($0) } })
  }

  private static func records<Record: IdentifiedFolioRecord>(_ stored: JSONValue?) -> [Record] {
    (stored?.arrayValue ?? []).compactMap { entry -> Record? in
      guard let members = entry.objectValue, let id = members["id"].flatMap(FolioID<Record.Scope>.init(stored:)) else { return nil }
      let reader = FolioMemberReader<Record.Field>(Dictionary(uniqueKeysWithValues: members.map { (ExactString($0.key), $0.value) }))
      return try? Record(id: id, reading: reader)
    }
  }
}
