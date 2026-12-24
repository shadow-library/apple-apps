import Foundation
import ShadowCore

public struct HTMLDocument: Hashable, Sendable {
  /// The page title of a Notion export, or else the `title` element.
  public var title: String?
  public var icon: PageIcon?
  public var cover: FileReference?
  public var summary: String?
  public var language: String?
  public var meta: [MarkupField]
  public var branches: [BlockBranch]
  /// The databases and row properties of a Notion export or one of ours. An ordinary table is only a block.
  public var tables: [HTMLTable]
  /// The blocks that `#name` in an address leads to.
  public var anchors: [String: BlockID] = [:]

  public init(title: String? = nil, meta: [MarkupField] = [], branches: [BlockBranch] = [], tables: [HTMLTable] = []) {
    self.title = title
    self.meta = meta
    self.branches = branches
    self.tables = tables
  }
}

public struct HTMLTable: Hashable, Sendable {
  public enum Role: Hashable, Sendable {
    /// A database shown in the page. `block` is the table that stands for it among the blocks, so that an importer can put a view there.
    case collection
    /// The page's own properties, one column each and one row. They are no part of the blocks.
    case properties
  }

  public struct Column: Hashable, Sendable {
    public var name: String
    /// What the export says the column holds; nil when it does not say.
    public var type: PropertyType?

    public init(name: String, type: PropertyType? = nil) {
      self.name = name
      self.type = type
    }
  }

  public var role: Role
  public var title: String?
  public var block: BlockID?
  /// A column without a header has the name "".
  public var columns: [Column]
  /// Each with one cell for each column.
  public var rows: [[HTMLCell]]

  public init(role: Role, title: String? = nil, block: BlockID? = nil, columns: [Column] = [], rows: [[HTMLCell]] = []) {
    self.role = role
    self.title = title
    self.block = block
    self.columns = columns
    self.rows = rows
  }
}

public struct HTMLCell: Hashable, Sendable {
  public struct Option: Hashable, Sendable {
    public var name: String
    public var color: FolioColor?

    public init(name: String, color: FolioColor? = nil) {
      self.name = name
      self.color = color
    }
  }

  /// Everything the cell shows, options by name.
  public var text: RichText
  public var options: [Option]
  public var files: [FileReference]
  /// Set when the cell is a check box.
  public var isChecked: Bool?

  public init(text: RichText = .empty, options: [Option] = [], files: [FileReference] = [], isChecked: Bool? = nil) {
    self.text = text
    self.options = options
    self.files = files
    self.isChecked = isChecked
  }
}

/// Reads any HTML as the blocks a browser would show: pages saved from the web, what other programs copy, and Notion's export. Nothing in it is run or fetched.
public enum HTMLReader {
  public struct Options: Sendable {
    /// Takes a first heading of level 1 for the title when the document has no other title or the same one.
    public var takesTitle = false
    public var resolver = MarkupResolver()
    public var limits = MarkupLimits()
    public var makeID: @Sendable () -> UUID = { UUID.v7() }

    public init() {}
  }

  public static func read(_ html: String, options: Options = Options()) throws(FolioError) -> HTMLDocument {
    try options.limits.check(bytes: html.utf8.count)
    var builder = HTMLBuilder(MarkupByte.lines(of: html), BlockMaker(resolver: options.resolver, makeID: options.makeID), blockLimit: options.limits.blocks)
    var document = builder.read()
    try options.limits.check(blocks: builder.blockCount)
    if options.takesTitle, let first = document.branches.first, first.block.type == .heading1, first.children.isEmpty, !first.block.text.isBlank,
      document.title == nil || document.title == first.block.text.plain
    {
      document.title = first.block.text.plain
      document.branches.removeFirst()
    }
    return document
  }

  /// HTML that stands in a Markdown document.
  static func fragment(_ bytes: [UInt8], _ maker: BlockMaker) -> [BlockBranch] {
    var builder = HTMLBuilder(bytes, maker, blockLimit: .max)
    return builder.read().branches
  }

  /// Whether HTML holds only elements that become blocks or styles here.
  static func understands(_ bytes: [UInt8]) -> Bool {
    var tokens = HTMLTokens(bytes)
    var hasTag = false
    while let token = tokens.next() {
      guard case .tag(let tag) = token else { continue }
      if tag.tag == .other || tag.tag.isHidden { return false }
      hasTag = true
    }
    return hasTag
  }
}
