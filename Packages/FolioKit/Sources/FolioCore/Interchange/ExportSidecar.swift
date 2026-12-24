import Foundation
import ShadowCore
import ShadowStore

/// What Markdown and CSV cannot say, in a file of its own beside them: which page a file is, what its properties are and how its views look. Other apps pass over it.
/// Files win over it, since the owner may have edited them in between: it only fills in what a file has no place for.
public struct ExportSidecar: Equatable, Sendable {
  public static let fileName = "folio.json"
  public static let format = "com.shadow.apps.folio.export"
  public static let version = 1
  /// A larger one was not written by an export.
  public static let maximumBytes = 256 * 1024 * 1024

  public struct Item: Equatable, Sendable {
    public var page: PageRecord
    /// The page's file from the root of the export; nil when it has none, as a folder, a database without text and a row whose values are all there is to it.
    public var path: String?
    /// The folder or, for a database, also the CSV file that stands for it.
    public var folder: String?
    public var table: String?
    public var tags: [TagID]
    public var cells: [PropertyID: CellValue]
    /// What the files say for each cell. While a file still says it, the value in `cells` is the exact one; otherwise the owner changed the file.
    public var written: [PropertyID: String]
    /// The digest of the page's file as it was written: `sha256Hex` of its bytes. While the file still has it and there are no `blocks`, the file says all of the page.
    public var digest: String?
    public var database: DatabaseContent?
    /// The page's blocks where its text does not say all of them. What the owner changed in the file goes before them.
    public var blocks: [BlockBranch]?
    /// The page's file as it was written, where `blocks` are. What the file says otherwise by now was changed by the owner, and the rest is still as `blocks` have it.
    public var text: String?

    public init(
      _ page: PageRecord, path: String? = nil, folder: String? = nil, table: String? = nil, tags: [TagID] = [], cells: [PropertyID: CellValue] = [:],
      written: [PropertyID: String] = [:], digest: String? = nil, database: DatabaseContent? = nil, blocks: [BlockBranch]? = nil, text: String? = nil
    ) {
      self.page = page
      self.path = path
      self.folder = folder
      self.table = table
      self.tags = tags
      self.cells = cells
      self.written = written
      self.digest = digest
      self.database = database
      self.blocks = blocks
      self.text = text
    }
  }

  /// The outermost pages, in order.
  public var roots: [PageID]
  public var items: [Item]
  public var tags: [TagRecord]
  /// The attachments by their path from the root of the export.
  public var files: [String: FileReference]

  public init(roots: [PageID] = [], items: [Item] = [], tags: [TagRecord] = [], files: [String: FileReference] = [:]) {
    self.roots = roots
    self.items = items
    self.tags = tags
    self.files = files
  }
}

extension ExportSidecar {
  public func encoded() -> Data {
    CanonicalJSON.encode(
      .object([
        "format": .string(Self.format), "version": Self.version.stored, "roots": roots.stored, "pages": .array(items.map(\.stored)),
        "tags": .array(tags.map(Self.json)), "files": .object(files.mapValues(\.stored)),
      ]))
  }

  /// Nil for anything an export did not write, and for one that a newer version wrote in another way: the files are then read for themselves. A record this build cannot
  /// read is left out.
  public init?(_ data: Data) {
    guard data.count <= Self.maximumBytes, let stored = try? JSONDecoder().decode(JSONValue.self, from: data), stored["format"]?.stringValue == Self.format,
      let version = stored["version"].flatMap(Int.init(stored:)), version == Self.version
    else { return nil }
    roots = (stored["roots"]?.arrayValue ?? []).compactMap(PageID.init(stored:))
    items = (stored["pages"]?.arrayValue ?? []).compactMap(Item.init(stored:))
    tags = Self.records(stored["tags"])
    files = (stored["files"]?.objectValue ?? [:]).compactMapValues(FileReference.init(stored:))
  }

  fileprivate static func json(_ record: some IdentifiedFolioRecord) -> JSONValue {
    var members = record.members.values
    members["id"] = record.id.stored
    return .object(members)
  }

  fileprivate static func record<Record: IdentifiedFolioRecord>(_ stored: JSONValue?) -> Record? {
    guard let members = stored?.objectValue, let id = members["id"].flatMap(FolioID<Record.Scope>.init(stored:)) else { return nil }
    return try? Record(id: id, reading: FolioMemberReader(Dictionary(uniqueKeysWithValues: members.map { (ExactString($0.key), $0.value) })))
  }

  fileprivate static func records<Record: IdentifiedFolioRecord>(_ stored: JSONValue?) -> [Record] { (stored?.arrayValue ?? []).compactMap(record) }
}

extension ExportSidecar.Item {
  fileprivate var stored: JSONValue {
    var members = ["page": ExportSidecar.json(page)]
    members["path"] = path.map(JSONValue.string)
    members["folder"] = folder.map(JSONValue.string)
    members["table"] = table.map(JSONValue.string)
    members["digest"] = digest.map(JSONValue.string)
    if !tags.isEmpty { members["tags"] = tags.stored }
    if !cells.isEmpty { members["cells"] = .object(Dictionary(uniqueKeysWithValues: cells.map { ($0.key.text, $0.value.stored) })) }
    if !written.isEmpty { members["written"] = .object(Dictionary(uniqueKeysWithValues: written.map { ($0.key.text, .string($0.value)) })) }
    members["database"] = database.map { database in
      .object([
        "properties": .array(database.properties.map(ExportSidecar.json)), "options": .array(database.options.map(ExportSidecar.json)),
        "views": .array(database.views.map(ExportSidecar.json)),
      ])
    }
    members["blocks"] = blocks.flatMap { try? CanonicalJSON.decode(BlockClipboard.data($0), mode: .lenient) }
    members["text"] = text.map(JSONValue.string)
    return .object(members)
  }

  fileprivate init?(stored: JSONValue) {
    guard let page: PageRecord = ExportSidecar.record(stored["page"]) else { return nil }
    self.init(page)
    path = stored["path"]?.stringValue
    folder = stored["folder"]?.stringValue
    table = stored["table"]?.stringValue
    digest = stored["digest"]?.stringValue
    tags = (stored["tags"]?.arrayValue ?? []).compactMap(TagID.init(stored:))
    cells = Self.byProperty(stored["cells"], CellValue.init(stored:))
    written = Self.byProperty(stored["written"], \.stringValue)
    database = stored["database"].map { database in
      DatabaseContent(
        properties: ExportSidecar.records(database["properties"]), options: ExportSidecar.records(database["options"]), views: ExportSidecar.records(database["views"]))
    }
    blocks = stored["blocks"].flatMap { try? BlockClipboard.branches(in: CanonicalJSON.encode($0)) }
    text = stored["text"]?.stringValue
  }

  private static func byProperty<Value>(_ stored: JSONValue?, _ read: (JSONValue) -> Value?) -> [PropertyID: Value] {
    let values = (stored?.objectValue ?? [:]).compactMap { name, value in PropertyID(name).flatMap { id in read(value).map { (id, $0) } } }
    return Dictionary(values) { first, _ in first }
  }
}
