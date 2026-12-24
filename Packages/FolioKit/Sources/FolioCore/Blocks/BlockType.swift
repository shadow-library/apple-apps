/// The names are frozen: a synced block carries them.
public enum BlockType: String, CaseIterable, Hashable, Sendable {
  case paragraph
  case heading1 = "heading_1"
  case heading2 = "heading_2"
  case heading3 = "heading_3"
  case bulleted
  case numbered
  case todo
  case toggle
  case quote
  case callout
  case code
  case divider
  case image
  case file
  case bookmark
  case table
  case tableRow = "table_row"
  case columns
  case column
  case pageLink = "page_link"
  case databaseView = "database_view"
  /// Shows the blocks of a reusable block, which is a template's page, in place.
  case synced
  /// In a template, blocks kept only when a form's answer matches.
  case conditional
  case contents

  /// Whether the block is a line of rich text the owner types into.
  public var hasText: Bool {
    switch self {
    case .paragraph, .heading1, .heading2, .heading3, .bulleted, .numbered, .todo, .toggle, .quote, .callout, .code: true
    case .divider, .image, .file, .bookmark, .table, .tableRow, .columns, .column, .pageLink, .databaseView, .synced, .conditional, .contents: false
    }
  }

  /// Whether other blocks can be nested in it by indenting or dropping.
  public var acceptsChildren: Bool {
    switch self {
    case .paragraph, .heading1, .heading2, .heading3, .bulleted, .numbered, .todo, .toggle, .quote, .callout, .column, .conditional: true
    case .code, .divider, .image, .file, .bookmark, .table, .tableRow, .columns, .pageLink, .databaseView, .synced, .contents: false
    }
  }

  /// Blocks that exist only inside one kind of parent.
  public var requiredParent: BlockType? {
    switch self {
    case .tableRow: .table
    case .column: .columns
    default: nil
    }
  }

  public var isHeading: Bool { headingLevel != nil }

  public var headingLevel: Int? {
    switch self {
    case .heading1: 1
    case .heading2: 2
    case .heading3: 3
    default: nil
    }
  }

  public var isListItem: Bool {
    switch self {
    case .bulleted, .numbered, .todo, .toggle: true
    default: false
    }
  }

  /// What Return makes after a line of this type.
  public var continuation: BlockType { self == .bulleted || self == .numbered || self == .todo ? self : .paragraph }
}
