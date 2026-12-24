import ShadowCore
import ShadowSync

public struct TableColumn: Hashable, Sendable, StoredValue {
  public let id: String
  /// In points; nil shares what is left.
  public var width: Int?

  public init(id: String, width: Int? = nil) {
    self.id = id
    self.width = width
  }

  public init?(stored: JSONValue) {
    guard let id = stored["id"]?.stringValue, !id.isEmpty else { return nil }
    self.init(id: id, width: stored["width"].flatMap(Int.init(stored:)))
  }

  public var stored: JSONValue { .object(["id": .string(id)].merging(width.map { ["width": $0.stored] } ?? [:]) { $1 }) }
}

/// Where a picture narrower than the page stands.
public enum BlockAlignment: String, CaseIterable, Hashable, Sendable {
  case leading, center, trailing
}

/// What a block has beyond its text. Each block type reads the members that concern it; the others stay as they are, so turning a block into another type and
/// back loses nothing.
public struct BlockAttributes: AttributeTexts {
  public var members: [String: JSONValue] = [:]

  public init() {}

  /// The versions of the texts among them are the record's.
  public init?(stored: JSONValue) {
    guard let members = stored.objectValue else { return nil }
    self.members = members
    self.members[AttributeMember.versions] = nil
  }

  /// The colour of the block's text or, for a callout, its background.
  public var color: FolioColor? {
    get { members["color"]?.stringValue.flatMap(FolioColor.init(rawValue:)) }
    set { members["color"] = newValue.map { .string($0.rawValue) } }
  }

  /// A heading that folds what is nested in it.
  public var isToggleable: Bool {
    get { flag("toggle") }
    set { setFlag("toggle", newValue) }
  }

  public var icon: PageIcon? {
    get { value("icon") }
    set { set("icon", newValue) }
  }

  public var language: String? {
    get { value("language") }
    set { set("language", newValue) }
  }

  public var wrapsLines: Bool {
    get { flag("wrap") }
    set { setFlag("wrap", newValue) }
  }

  public var file: FileReference? {
    get { value("file") }
    set { set("file", newValue) }
  }

  public var caption: RichText {
    get { text(at: .caption) }
    set { setText(newValue, at: .caption) }
  }

  /// An image's width in thousandths of the page; nil fills it.
  public var widthPermille: Int? {
    get { value("width") }
    set { set("width", newValue.map { min(max($0, 100), 1000) }) }
  }

  public var alignment: BlockAlignment {
    get { choice("align", .leading) }
    set { setChoice("align", newValue, default: .leading) }
  }

  /// A column's share of its row, in thousandths; nil shares what is left.
  public var columnPermille: Int? {
    get { value("share") }
    set { set("share", newValue.map { min(max($0, 50), 1000) }) }
  }

  public var url: String? {
    get { value("url") }
    set { set("url", newValue) }
  }

  public var linkTitle: String? {
    get { value("title") }
    set { set("title", newValue) }
  }

  public var linkSummary: String? {
    get { value("summary") }
    set { set("summary", newValue) }
  }

  public var tableColumns: [TableColumn] {
    get { value("columns") ?? [] }
    set { set("columns", newValue) }
  }

  public var hasHeaderRow: Bool {
    get { flag("header_row") }
    set { setFlag("header_row", newValue) }
  }

  public var hasHeaderColumn: Bool {
    get { flag("header_column") }
    set { setFlag("header_column", newValue) }
  }

  /// A table row's cells by column id.
  public var cells: [String: RichText] {
    get { members[AttributeMember.cells]?.objectValue?.compactMapValues(RichText.init(stored:)) ?? [:] }
    set { members[AttributeMember.cells] = .object(newValue.filter { !$0.value.isEmpty }.mapValues(\.stored)) }
  }

  func text(at place: AttributePlace) -> RichText { json(at: place).flatMap(RichText.init(stored:)) ?? .empty }
  mutating func setText(_ text: RichText, at place: AttributePlace) { setValue(text.isEmpty ? nil : text, at: place) }

  /// The page a page link shows, or the database a database view shows.
  public var page: PageID? {
    get { value("page") }
    set { set("page", newValue) }
  }

  public var view: ViewID? {
    get { value("view") }
    set { set("view", newValue) }
  }

  /// The reusable block a synced block shows.
  public var template: TemplateID? {
    get { value("template") }
    set { set("template", newValue) }
  }

  public var condition: TemplateCondition? {
    get { value("condition") }
    set { set("condition", newValue) }
  }
}
